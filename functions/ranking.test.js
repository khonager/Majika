const {test} = require("node:test");
const assert = require("node:assert/strict");
const {rank} = require("./ranking");

const fixture = {request:"quiet puzzle", filters:["Mystery"],
  candidates:["Glass Shore","Blue Hill"].map((title,id)=>({
    id,title,format:"GAME",synopsis:"A puzzle",tags:["Mystery"],
    evidence:["Mystery matches a favorite"],cautions:[],
  }))};
const answer = {ranking:[{id:1,why:[0]},{id:0,why:[0]}]};

function mock(output = answer, status = "completed") {
  const calls = [];
  return {owner:"synthetic",uid:"synthetic",key:"placeholder",model:"gpt-6-luna",calls,
    reserve:async()=>calls.push("reserved"),
    send:async(url, options)=>{
      assert.equal(url,"https://api.openai.com/v1/responses");
      calls.push(JSON.parse(options.body));
      return {ok:true,json:async()=>({status,output:[
        {type:"reasoning"},{type:"message",content:[{type:"output_text",text:JSON.stringify(output)}]},
      ]})};
    }};
}

for(const model of ["gpt-6-luna","gpt-6-astra"])test(model+" strict comparison",async()=>{
  const deps=mock(); deps.model=model;
  assert.deepEqual(await rank(fixture,deps),answer);
  const [reserved,body]=deps.calls;
  assert.equal(reserved,"reserved");
  assert.equal(body.model,model);
  assert.equal(body.store,false);
  assert.equal(body.text.format.strict,true);
  assert.equal(body.max_output_tokens,6000);
  for(const key of ["temperature","max_tokens","tools"]) assert.ok(!(key in body));
  assert.deepEqual(JSON.parse(body.input),fixture);
});
test("authorization and input limits precede quota reservation or network",async()=>{
  for (const change of [{uid:""},{uid:"another"},{owner:null},{model:"unknown"}]){
    const deps={...mock(),...change};
    await assert.rejects(rank(fixture,deps));
    assert.equal(deps.calls.length,0);
  }
  for(const bad of [{request:"sk-proj-synthetic"},{url:"x"},{request:"a".repeat(501)},{candidates:[]},{model:"override"}]){
    const deps=mock();
    await assert.rejects(rank({...fixture,...bad},deps));
    assert.equal(deps.calls.length,0);
  }
  await assert.rejects(rank(fixture,{...mock(),reserve:async()=>{throw Error("limit")}}));
});
test("refuse fabricated, partial, duplicate, unsafe evidence or extra fields",async()=>{
  for(const bad of [{id:2,why:[0]}, {id:1,why:[0]}, {id:0,why:[1]},
      {id:0,why:[]},{id:0,why:[0,0]},{id:0,why:[0],title:"fake"}]){
    await assert.rejects(rank(fixture,mock({ranking:[answer.ranking[0],bad]})));
  }
  await assert.rejects(rank(fixture,mock(answer,"incomplete")));
  await assert.rejects(rank(fixture,mock({ranking:[]})));
  await assert.rejects(rank(fixture,{...mock(),send:async()=>({ok:false})}));
});
