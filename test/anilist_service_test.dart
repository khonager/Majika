import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:majika/core/models/recommendation_query.dart';
import 'package:majika/core/services/anilist_service.dart';

void main() {
  test(
    'recovers from a short AniList rate limit and stops at the last page',
    () async {
      var searches = 0;
      final service = AniListService(
        client: MockClient((request) async {
          if (request.body.contains('GenreCollection')) {
            return _json({
              'data': {'GenreCollection': [], 'MediaTagCollection': []},
            });
          }
          if (++searches == 1) {
            return http.Response('', 429, headers: {'retry-after': '0'});
          }
          return _json({
            'data': {
              'Page': {
                'media': [_candidateJson(1, 'Test')],
                'pageInfo': {'hasNextPage': false},
              },
            },
          });
        }),
      );
      final items = await service.searchRecommendationCandidates(
        const RecommendationQuery(mediaTypes: {'ANIME'}),
      );
      expect(items.single.title, 'Test');
      expect(searches, 2);
    },
  );

  test(
    'a missed title search does not return unrelated popular releases',
    () async {
      final service = AniListService(
        client: MockClient((request) async {
          if (request.body.contains('GenreCollection')) {
            return _json({'data': {}});
          }
          final variables = jsonDecode(request.body)['variables'] as Map;
          return _json({
            'data': {
              'Page': {
                'media': variables.containsKey('search')
                    ? []
                    : [_candidateJson(1, 'Something Else')],
                'pageInfo': {'hasNextPage': false},
              },
            },
          });
        }),
      );
      final items = await service.searchRecommendationCandidates(
        const RecommendationQuery(request: 'xyzquux', mediaTypes: {'ANIME'}),
      );
      expect(items, isEmpty);
    },
  );

  test('parses public AniList collection entries into normalized media', () {
    final items = AniListService.parseUserCollection({
      'data': {
        'MediaListCollection': {
          'lists': [
            {
              'entries': [
                {
                  'score': 92,
                  'status': 'COMPLETED',
                  'progress': 12,
                  'updatedAt': 100,
                  'media': {
                    'id': 1,
                    'type': 'ANIME',
                    'format': 'TV',
                    'title': {
                      'userPreferred': 'Odd Taxi',
                      'romaji': 'Odd Taxi',
                      'english': 'Odd Taxi',
                    },
                    'coverImage': {
                      'extraLarge': 'https://example.com/cover.jpg',
                    },
                    'genres': ['Mystery', 'Drama'],
                    'siteUrl': 'https://anilist.co/anime/1',
                    'characters': {
                      'nodes': [
                        {
                          'name': {'userPreferred': 'Hiroshi Odokawa'},
                        },
                      ],
                    },
                    'studios': {
                      'nodes': [
                        {'name': 'OLM'},
                      ],
                    },
                    'averageScore': 84,
                    'popularity': 120000,
                    'episodes': 13,
                    'chapters': null,
                    'status': 'FINISHED',
                    'startDate': {'year': 2021},
                    'description': 'A mystery.',
                  },
                },
              ],
            },
          ],
        },
      },
    });

    expect(items, hasLength(1));
    expect(items.first.id, 'anilist_1');
    expect(items.first.title, 'Odd Taxi');
    expect(items.first.rating, 9.2);
    expect(items.first.status, 'COMPLETED');
    expect(items.first.tags, contains('Mystery'));
    expect(items.first.siteUrl, 'https://anilist.co/anime/1');
    expect(items.first.characters, contains('Hiroshi Odokawa'));
    expect(items.first.studios, contains('OLM'));
  });

  test('parses recommendation candidates', () {
    final items = AniListService.parseCandidates({
      'data': {
        'Page': {
          'media': [
            {
              'id': 2,
              'type': 'MANGA',
              'format': 'MANGA',
              'title': {
                'userPreferred': 'Witch Hat Atelier',
                'romaji': 'Tongari Boushi no Atelier',
                'english': 'Witch Hat Atelier',
              },
              'coverImage': {'large': 'https://example.com/manga.jpg'},
              'genres': ['Fantasy'],
              'siteUrl': 'https://anilist.co/manga/2',
              'characters': {
                'nodes': [
                  {
                    'name': {'userPreferred': 'Coco'},
                  },
                ],
              },
              'studios': {'nodes': []},
              'averageScore': 86,
              'popularity': 80000,
              'episodes': null,
              'chapters': null,
              'status': 'RELEASING',
              'startDate': {'year': 2016},
              'description': 'A magical apprenticeship.',
            },
          ],
        },
      },
    });

    expect(items, hasLength(1));
    expect(items.first.mediaType, 'MANGA');
    expect(items.first.rating, 8.6);
    expect(items.first.serviceLabel, 'AniList');
    expect(items.first.siteUrl, 'https://anilist.co/manga/2');
    expect(items.first.characters, contains('Coco'));
  });

  test('parses AniList favorite characters and studios as taste signals', () {
    final signals = AniListService.parseTasteSignals({
      'data': {
        'User': {
          'favourites': {
            'characters': {
              'nodes': [
                {
                  'name': {'userPreferred': 'Coco'},
                },
              ],
            },
            'staff': {
              'nodes': [
                {
                  'name': {'userPreferred': 'Naoko Yamada'},
                },
              ],
            },
            'studios': {
              'nodes': [
                {'name': 'Kyoto Animation'},
              ],
            },
          },
        },
      },
    });

    expect(signals.favoriteCharacters, contains('Coco'));
    expect(signals.favoriteStaff, contains('Naoko Yamada'));
    expect(signals.favoriteStudios, contains('Kyoto Animation'));
  });

  test(
    'search relaxes over-specific AniList tags when no results match',
    () async {
      final requests = <Map<String, dynamic>>[];
      final service = AniListService(
        client: MockClient((request) async {
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          final graphQuery = payload['query'] as String;
          if (graphQuery.contains('GenreCollection')) {
            return _json({
              'data': {
                'GenreCollection': ['Comedy'],
                'MediaTagCollection': [
                  {'name': 'Family Life'},
                  {'name': 'Go'},
                  {'name': 'Kids'},
                ],
              },
            });
          }

          final variables = Map<String, dynamic>.from(
            payload['variables'] as Map,
          );
          requests.add(variables);

          if (variables.containsKey('tagIn')) {
            return _json({
              'data': {
                'Page': {'media': []},
              },
            });
          }

          return _json({
            'data': {
              'Page': {
                'media': [
                  {
                    'id': 10,
                    'type': 'ANIME',
                    'format': 'TV',
                    'title': {
                      'userPreferred': 'Family Comedy',
                      'romaji': 'Family Comedy',
                      'english': null,
                    },
                    'coverImage': {'large': 'https://example.com/family.jpg'},
                    'genres': ['Comedy'],
                    'tags': [
                      {
                        'name': 'Family Life',
                        'rank': 80,
                        'isMediaSpoiler': false,
                        'isAdult': false,
                      },
                    ],
                    'siteUrl': 'https://anilist.co/anime/10',
                    'characters': {'nodes': []},
                    'studios': {'nodes': []},
                    'averageScore': 82,
                    'popularity': 50000,
                    'episodes': 12,
                    'chapters': null,
                    'status': 'FINISHED',
                    'startDate': {'year': 2024},
                    'description': 'A family comedy.',
                  },
                ],
              },
            },
          });
        }),
      );

      final results = await service.searchRecommendationCandidates(
        const RecommendationQuery(
          request: 'family anime that is good to watch with kids and parents',
        ).withInferredSelections(const ['Comedy', 'Family Life', 'Go', 'Kids']),
      );

      expect(results, hasLength(1), reason: requests.toString());
      expect(results.single.title, 'Family Comedy');
      expect(requests, hasLength(2));
      expect(requests.first['tagIn'], contains('Family Life'));
      expect(requests.first['tagIn'], isNot(contains('Go')));
      expect(requests.first['tagIn'], isNot(contains('Kids')));
      expect(requests.last, isNot(contains('tagIn')));
    },
  );

  test('search infers against the fetched AniList tag catalog', () async {
    final requests = <Map<String, dynamic>>[];
    final service = AniListService(
      client: MockClient((request) async {
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        final graphQuery = payload['query'] as String;
        if (graphQuery.contains('GenreCollection')) {
          return _json({
            'data': {
              'GenreCollection': ['Romance'],
              'MediaTagCollection': [
                {'name': 'Achronological Order'},
                {'name': "Boys' Love"},
                {'name': 'School'},
              ],
            },
          });
        }

        final variables = Map<String, dynamic>.from(
          payload['variables'] as Map,
        );
        requests.add(variables);
        return _json({
          'data': {
            'Page': {
              'media': [
                {
                  'id': 11,
                  'type': 'ANIME',
                  'format': 'TV',
                  'title': {
                    'userPreferred': 'Out of Order',
                    'romaji': 'Out of Order',
                    'english': null,
                  },
                  'coverImage': {'large': 'https://example.com/order.jpg'},
                  'genres': ['Romance'],
                  'tags': [
                    {
                      'name': 'Achronological Order',
                      'rank': 80,
                      'isMediaSpoiler': false,
                      'isAdult': false,
                    },
                  ],
                  'siteUrl': 'https://anilist.co/anime/11',
                  'characters': {'nodes': []},
                  'studios': {'nodes': []},
                  'averageScore': 80,
                  'popularity': 20000,
                  'episodes': 12,
                  'chapters': null,
                  'status': 'FINISHED',
                  'startDate': {'year': 2024},
                  'description': 'A story told out of order.',
                },
              ],
            },
          },
        });
      }),
    );

    final results = await service.searchRecommendationCandidates(
      const RecommendationQuery(request: 'achronological order anime'),
    );

    expect(results.single.title, 'Out of Order');
    expect(requests.single['tagIn'], contains('Achronological Order'));
    expect(requests.single['search'], isNull);
    expect(requests.single['perPage'], 50);
  });

  test(
    'suggested title lookup uses one page and skips tag discovery',
    () async {
      final requests = <Map<String, dynamic>>[];
      final service = AniListService(
        client: MockClient((request) async {
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          expect(payload['query'], isNot(contains('GenreCollection')));
          requests.add(Map<String, dynamic>.from(payload['variables'] as Map));
          return _json({
            'data': {
              'Page': {'media': <Object>[]},
            },
          });
        }),
      );

      final results = await service.searchSuggestedTitle(
        const RecommendationQuery(
          request: 'Missing Title',
          mediaTypes: {'ANIME'},
        ),
      );

      expect(results, isEmpty);
      expect(requests, hasLength(1));
      expect(requests.single['type'], 'ANIME');
      expect(requests.single['search'], 'Missing Title');
      expect(requests.single['perPage'], 10);
      expect(requests.single['page'], 1);
    },
  );

  test(
    'descriptive AniList title-search miss falls back to broader candidates',
    () async {
      final requests = <Map<String, dynamic>>[];
      final service = AniListService(
        client: MockClient((request) async {
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          final graphQuery = payload['query'] as String;
          if (graphQuery.contains('GenreCollection')) {
            return _json({
              'data': {
                'GenreCollection': <String>[],
                'MediaTagCollection': <Object>[],
              },
            });
          }

          final variables = Map<String, dynamic>.from(
            payload['variables'] as Map,
          );
          requests.add(variables);

          if (variables.containsKey('search')) {
            return _json({
              'data': {
                'Page': {'media': <Object>[]},
              },
            });
          }

          return _json({
            'data': {
              'Page': {
                'media': [
                  _candidateJson(
                    30,
                    'Generic Popular Show',
                    description:
                        'A main character changes his life while living in a city.',
                  ),
                  _candidateJson(
                    20623,
                    'Body Clue Match',
                    description:
                        'An alien creature takes control of his hand and becomes a talking companion.',
                  ),
                ],
              },
            },
          });
        }),
      );

      final results = await service.searchRecommendationCandidates(
        const RecommendationQuery(
          request:
              'the main characters hand turns into a living thing that he can talk to',
          interpretedRequest:
              'main characters hand turns into living thing talks to me',
          mediaTypes: {'ANIME'},
        ),
      );

      expect(results.map((item) => item.title), ['Body Clue Match']);
      expect(requests.first['search'], contains('hand'));
      expect(requests.first['sort'], contains('SEARCH_MATCH'));
      expect(requests.last, isNot(contains('search')));
      expect(requests.last['sort'], ['POPULARITY_DESC']);
    },
  );

  test('broad series search discovers candidates on deeper pages', () async {
    final pages = <int>[];
    final service = AniListService(
      client: MockClient((request) async {
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        final graphQuery = payload['query'] as String;
        if (graphQuery.contains('GenreCollection')) {
          return _json({
            'data': {
              'GenreCollection': <String>[],
              'MediaTagCollection': <Object>[],
            },
          });
        }

        final variables = Map<String, dynamic>.from(
          payload['variables'] as Map,
        );
        final page = variables['page'] as int;
        pages.add(page);
        expect(variables['formatIn'], containsAll(['TV', 'OVA', 'ONA']));
        if (page == 3) {
          return _json({
            'data': {
              'Page': {'media': <Object>[]},
            },
          });
        }
        return _json({
          'data': {
            'Page': {
              'media': [_candidateJson(page, 'Series page $page')],
            },
          },
        });
      }),
    );

    final results = await service.searchRecommendationCandidates(
      const RecommendationQuery(
        request: 'anime recommendation for beginners',
        mediaTypes: {'ANIME'},
        formats: {'TV', 'OVA', 'ONA', 'SPECIAL'},
      ),
    );

    expect(pages, [1, 2, 3]);
    expect(results.map((item) => item.title), [
      'Series page 1',
      'Series page 2',
    ]);
  });
}

http.Response _json(Map<String, Object?> body) {
  return http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json'},
  );
}

Map<String, Object?> _candidateJson(
  int id,
  String title, {
  String description = 'An approachable series.',
}) {
  return {
    'id': id,
    'type': 'ANIME',
    'format': 'TV',
    'title': {'userPreferred': title, 'romaji': title, 'english': null},
    'coverImage': {'large': 'https://example.com/$id.jpg'},
    'genres': ['Comedy'],
    'tags': <Object>[],
    'siteUrl': 'https://anilist.co/anime/$id',
    'characters': {'nodes': <Object>[]},
    'studios': {'nodes': <Object>[]},
    'averageScore': 80,
    'popularity': 1000,
    'episodes': 12,
    'chapters': null,
    'status': 'FINISHED',
    'isAdult': false,
    'startDate': {'year': 2024},
    'description': description,
  };
}
