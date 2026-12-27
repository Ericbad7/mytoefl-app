import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Local in-memory mock interceptor used when [Env.useMockApi] is `true`.
/// Allows testing every screen of the app offline without a remote backend.
class MockDioInterceptor extends Interceptor {
  String _userName = 'Demo Student';
  String _userEmail = 'demo@student.pens.ac.id';
  String _selectedTargetId = 'target-3';
  int _targetScore = 600;
  final Set<String> _bookmarkedIds = {'q-1', 'q-3'};
  final Set<String> _friendIds = {'user-2', 'user-3'};
  final Map<String, Map<String, String>> _submittedPacketAnswers = {};
  final Map<String, List<Map<String, dynamic>>> _claimAnswers = {};
  final Set<String> _completedPacketIds = {'ft-1', 'mt-1'};

  final List<Map<String, dynamic>> _gameHistory = [
    {
      '_id': 'hist-1',
      'user_id': 'user-1',
      'game_name': 'Word Scramble',
      'game_type': 'Vocabulary',
      'score': 90.0,
    },
    {
      '_id': 'hist-2',
      'user_id': 'user-1',
      'game_name': 'Synonym Pairing',
      'game_type': 'Synonym',
      'score': 85.0,
    },
    {
      '_id': 'hist-3',
      'user_id': 'user-1',
      'game_name': 'Speaking Practice',
      'game_type': 'Speaking',
      'score': 88.0,
    },
  ];

  static const List<Map<String, dynamic>> _allTargets = [
    {'id': 'target-1', '_id': 'target-1', 'name_level_target': 'Beginner', 'score_target': 450},
    {'id': 'target-2', '_id': 'target-2', 'name_level_target': 'Intermediate', 'score_target': 520},
    {'id': 'target-3', '_id': 'target-3', 'name_level_target': 'Upper Intermediate', 'score_target': 600},
    {'id': 'target-4', '_id': 'target-4', 'name_level_target': 'Advanced', 'score_target': 650},
  ];

  static const List<Map<String, dynamic>> _users = [
    {
      'id': 'user-1',
      'name': 'Demo Student',
      'email': 'demo@student.pens.ac.id',
      'level': 'Intermediate',
      'current_score': 540,
      'target_score': 600,
      'rank': 2,
      'total_score': 1850,
      'game_score': 950,
      'quiz_score': 900,
    },
    {
      'id': 'user-2',
      'name': 'Alya Pratama',
      'email': 'alya@toefl.app',
      'level': 'Advanced',
      'current_score': 610,
      'target_score': 650,
      'rank': 1,
      'total_score': 2120,
      'game_score': 1100,
      'quiz_score': 1020,
    },
    {
      'id': 'user-3',
      'name': 'Budi Santoso',
      'email': 'budi@toefl.app',
      'level': 'Intermediate',
      'current_score': 520,
      'target_score': 580,
      'rank': 3,
      'total_score': 1640,
      'game_score': 820,
      'quiz_score': 820,
    },
    {
      'id': 'user-4',
      'name': 'Clara Wijaya',
      'email': 'clara@toefl.app',
      'level': 'Intermediate',
      'current_score': 505,
      'target_score': 550,
      'rank': 4,
      'total_score': 1490,
      'game_score': 740,
      'quiz_score': 750,
    },
    {
      'id': 'user-5',
      'name': 'Dimas Saputra',
      'email': 'dimas@toefl.app',
      'level': 'Beginner',
      'current_score': 470,
      'target_score': 520,
      'rank': 5,
      'total_score': 1310,
      'game_score': 650,
      'quiz_score': 660,
    },
  ];

  static const String _readingPassage =
      '<p><b>The Impact of Urban Green Spaces</b></p>'
      '<p>Urban parks and green corridors play a vital role in regulating city temperatures. '
      'Through shade and evapotranspiration, trees can lower ambient air temperatures by several degrees '
      'compared to surrounding paved surfaces. Beyond climate moderation, access to green spaces has '
      'consistently been linked to reduced stress levels and stronger community cohesion.</p>';

  List<Map<String, dynamic>> _sampleQuestions() => [
        {
          'id': 'q-1',
          'question': 'The committee _____ its final decision before the end of the week.',
          'type_question': 'Structure',
          'nested_question_id': 'nq-1',
          'nested_question': '',
          'key_question': 'will announce',
          'multiple_choices': [
            {'id': 'c-1a', 'choice': 'will announce'},
            {'id': 'c-1b', 'choice': 'announcing'},
            {'id': 'c-1c', 'choice': 'announced to'},
            {'id': 'c-1d', 'choice': 'were announcing'},
          ],
          'answer': '',
          'bookmarked': _bookmarkedIds.contains('q-1') ? 1 : 0,
          'number': 1,
        },
        {
          'id': 'q-2',
          'question': 'Neither the professor nor the students _____ aware of the room change.',
          'type_question': 'Structure',
          'nested_question_id': 'nq-2',
          'nested_question': '',
          'key_question': 'were',
          'multiple_choices': [
            {'id': 'c-2a', 'choice': 'was'},
            {'id': 'c-2b', 'choice': 'were'},
            {'id': 'c-2c', 'choice': 'is'},
            {'id': 'c-2d', 'choice': 'has been'},
          ],
          'answer': '',
          'bookmarked': _bookmarkedIds.contains('q-2') ? 1 : 0,
          'number': 2,
        },
        {
          'id': 'q-3',
          'question': 'According to the passage, how do trees help cool urban areas?',
          'type_question': 'Reading',
          'nested_question_id': 'nq-3',
          'nested_question': _readingPassage,
          'key_question': 'Through shade and evapotranspiration',
          'multiple_choices': [
            {'id': 'c-3a', 'choice': 'By increasing paved surfaces'},
            {'id': 'c-3b', 'choice': 'Through shade and evapotranspiration'},
            {'id': 'c-3c', 'choice': 'By blocking all wind flow'},
            {'id': 'c-3d', 'choice': 'By absorbing vehicle exhaust exclusively'},
          ],
          'answer': '',
          'bookmarked': _bookmarkedIds.contains('q-3') ? 1 : 0,
          'number': 3,
        },
        {
          'id': 'q-4',
          'question': 'Which social benefit of green spaces is mentioned in the passage?',
          'type_question': 'Reading',
          'nested_question_id': 'nq-3',
          'nested_question': _readingPassage,
          'key_question': 'Stronger community cohesion',
          'multiple_choices': [
            {'id': 'c-4a', 'choice': 'Lower property taxes'},
            {'id': 'c-4b', 'choice': 'Faster public transit'},
            {'id': 'c-4c', 'choice': 'Stronger community cohesion'},
            {'id': 'c-4d', 'choice': 'Higher industrial output'},
          ],
          'answer': '',
          'bookmarked': _bookmarkedIds.contains('q-4') ? 1 : 0,
          'number': 4,
        },
      ];

  Map<String, dynamic> _buildQuiz(String id, String name, String typeId, String typeName) {
    final opt1a = {'_id': '${id}_o1a', 'quiz_content_id': '${id}_c1', 'options': 'has studied'};
    final opt1b = {'_id': '${id}_o1b', 'quiz_content_id': '${id}_c1', 'options': 'studied'};
    final opt1c = {'_id': '${id}_o1c', 'quiz_content_id': '${id}_c1', 'options': 'is studying'};
    final opt1d = {'_id': '${id}_o1d', 'quiz_content_id': '${id}_c1', 'options': 'studying'};

    final opt2a = {'_id': '${id}_o2a', 'quiz_content_id': '${id}_c2', 'options': 'abundant'};
    final opt2b = {'_id': '${id}_o2b', 'quiz_content_id': '${id}_c2', 'options': 'scarce'};
    final opt2c = {'_id': '${id}_o2c', 'quiz_content_id': '${id}_c2', 'options': 'fragile'};
    final opt2d = {'_id': '${id}_o2d', 'quiz_content_id': '${id}_c2', 'options': 'obscure'};

    return {
      '_id': id,
      'quiz_name': name,
      'quiz_type_id': typeId,
      'type': {
        '_id': typeId,
        'name': typeName,
        'desc': 'Interactive $typeName practice for TOEFL preparation',
      },
      'questions': [
        {
          '_id': '${id}_q1',
          'quiz_id': id,
          'question': 'Choose the grammatically correct option to complete the sentence.',
          'content': [
            {
              '_id': '${id}_c1',
              'quiz_question_id': '${id}_q1',
              'content': 'She _____ English for five years before moving to London.',
              'options': [opt1a, opt1b, opt1c, opt1d],
              'answer_key': {
                '_id': '${id}_ak1',
                'quiz_content_id': '${id}_c1',
                'quiz_option_id': opt1a['_id'],
                'explanation': 'Present/past perfect expresses an action continuing over a period of time.',
                'option': opt1a,
              },
            },
          ],
        },
        {
          '_id': '${id}_q2',
          'quiz_id': id,
          'question': 'Choose the word closest in meaning to "plentiful".',
          'content': [
            {
              '_id': '${id}_c2',
              'quiz_question_id': '${id}_q2',
              'content': 'Natural resources were once considered plentiful in the region.',
              'options': [opt2a, opt2b, opt2c, opt2d],
              'answer_key': {
                '_id': '${id}_ak2',
                'quiz_content_id': '${id}_c2',
                'quiz_option_id': opt2a['_id'],
                'explanation': '"Abundant" means existing in large quantities, matching "plentiful".',
                'option': opt2a,
              },
            },
          ],
        },
      ],
      'quiz_claim': [],
    };
  }

  List<Map<String, dynamic>> _allQuizzes() => [
        _buildQuiz('quiz-1', 'Core Vocabulary', 'qt-1', 'Vocabulary'),
        _buildQuiz('quiz-2', 'Listening Context', 'qt-2', 'Reading'),
        _buildQuiz('quiz-3', 'Verb Tenses & Clauses', 'qt-3', 'Grammar'),
        _buildQuiz('quiz-4', 'Academic Passages', 'qt-4', 'Reading'),
      ];

  Map<String, dynamic> _findQuiz(String id) {
    final quizzes = _allQuizzes();
    return quizzes.firstWhere((q) => q['_id'] == id, orElse: () => quizzes.first);
  }

  Response _ok(RequestOptions options, Map<String, dynamic> body) {
    return Response(
      requestOptions: options,
      statusCode: 200,
      data: json.encode(body),
    );
  }

  Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return data.map((k, v) => MapEntry(k.toString(), v));
    if (data is String && data.isNotEmpty) {
      try {
        final decoded = json.decode(data);
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {}
    }
    return {};
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final path = options.uri.path;
    final method = options.method.toUpperCase();
    final body = _asMap(options.data);
    debugPrint('[MOCK API] $method $path');

    // ---------------- AUTH ----------------
    if (path.endsWith('/login')) {
      final email = (body['email'] as String?)?.trim();
      if (email != null && email.isNotEmpty) {
        _userEmail = email;
      }
      return handler.resolve(_ok(options, {
        'code': 200,
        'success': true,
        'token': 'Bearer mock-demo-token',
        'message': 'Login success (Demo Mode)',
        'data': {
          'is_verified_register': true,
          'is_success_register': true,
        },
      }));
    }

    if (path.endsWith('/register')) {
      final name = (body['name'] as String?)?.trim();
      final email = (body['email'] as String?)?.trim();
      if (name != null && name.isNotEmpty) _userName = name;
      if (email != null && email.isNotEmpty) _userEmail = email;
      return handler.resolve(_ok(options, {
        'code': 200,
        'success': true,
        'token': 'Bearer mock-demo-token',
        'message': 'Register success (Demo Mode)',
        'data': {
          'is_verified_register': false,
          'is_success_register': true,
        },
      }));
    }

    if (path.endsWith('/users/new-otp') ||
        path.endsWith('/users/verify-otp') ||
        path.endsWith('/users/verify-otp-forgot') ||
        path.endsWith('/change/password')) {
      return handler.resolve(_ok(options, {
        'code': 200,
        'success': true,
        'message': 'OK',
        'data': {'success': true},
      }));
    }

    if (path.endsWith('/forgot')) {
      return handler.resolve(_ok(options, {
        'code': 200,
        'success': true,
        'message': 'OTP sent (use any code)',
        'data': {'token': 'Bearer mock-demo-token'},
      }));
    }

    if (path.endsWith('/check/password')) {
      return handler.resolve(_ok(options, {
        'code': 200,
        'success': true,
        'data': {'password': true},
      }));
    }

    // ---------------- PROFILE & FRIENDS ----------------
    if (path.endsWith('/users/profile')) {
      return handler.resolve(_ok(options, {
        'code': 200,
        'message': 'OK',
        'data': {
          'id': 'user-1',
          'level': 'Intermediate',
          'current_score': 540,
          'target_score': _targetScore,
          'name_user': _userName,
          'email_user': _userEmail,
          'rank': 2,
          'profile_image': '',
          'is_friend': false,
        },
      }));
    }

    if (path.contains('/spesify-user/')) {
      final userId = path.split('/').last;
      final found = _users.firstWhere(
        (u) => u['id'] == userId,
        orElse: () => _users.first,
      );
      return handler.resolve(_ok(options, {
        'code': 200,
        'message': 'OK',
        'data': {
          'id': found['id'],
          'level': found['level'],
          'current_score': found['current_score'],
          'target_score': found['target_score'],
          'name_user': found['id'] == 'user-1' ? _userName : found['name'],
          'email_user': found['id'] == 'user-1' ? _userEmail : found['email'],
          'rank': found['rank'],
          'profile_image': '',
          'is_friend': _friendIds.contains(found['id']),
        },
      }));
    }

    if (path.endsWith('/get-all/friends')) {
      final friends = _users
          .where((u) => _friendIds.contains(u['id']))
          .map((u) => {
                'id': u['id'],
                'level': u['level'],
                'current_score': u['current_score'],
                'target_score': u['target_score'],
                'name_user': u['name'],
                'email_user': u['email'],
                'rank': u['rank'],
                'profile_image': '',
                'is_friend': true,
              })
          .toList();
      return handler.resolve(_ok(options, {'code': 200, 'data': friends}));
    }

    if (path.endsWith('/search/friend')) {
      final query = ((body['name'] as String?) ?? '').toLowerCase();
      final matches = _users
          .where((u) =>
              u['id'] != 'user-1' &&
              (query.isEmpty || (u['name'] as String).toLowerCase().contains(query)))
          .map((u) => {
                'id': u['id'],
                'name': u['name'],
                'profile_image': '',
              })
          .toList();
      return handler.resolve(_ok(options, {'code': 200, 'data': matches}));
    }

    if (path.contains('/friend/process/add-patch/')) {
      final friendId = path.split('/').last;
      if (_friendIds.contains(friendId)) {
        _friendIds.remove(friendId);
      } else {
        _friendIds.add(friendId);
      }
      return handler.resolve(_ok(options, {'code': 200, 'success': true}));
    }

    if (path.endsWith('/edit/profile')) {
      if (options.data is FormData) {
        final fd = options.data as FormData;
        for (final field in fd.fields) {
          if (field.key == 'name' && field.value.trim().isNotEmpty) {
            _userName = field.value.trim();
          }
        }
      }
      return handler.resolve(_ok(options, {'code': 200, 'success': true}));
    }

    // ---------------- TARGETS & ONBOARDING ----------------
    if (path.endsWith('/get-onboarding-target')) {
      return handler.resolve(_ok(options, {'code': 200, 'data': _allTargets}));
    }

    if (path.endsWith('/get-all/targets')) {
      final selected = _allTargets.firstWhere(
        (t) => t['id'] == _selectedTargetId,
        orElse: () => _allTargets[2],
      );
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': {
          'selected_target': selected,
          'all_targets': _allTargets,
        },
      }));
    }

    if (path.endsWith('/add-and-patch-target')) {
      final targetId = body['target_id'] as String?;
      if (targetId != null) {
        final found = _allTargets.where((t) => t['id'] == targetId);
        if (found.isNotEmpty) {
          _selectedTargetId = targetId;
          _targetScore = found.first['score_target'] as int;
        }
      }
      return handler.resolve(_ok(options, {'code': 200, 'success': true}));
    }

    // ---------------- SCORE & TESTS ----------------
    if (path.endsWith('/get-score-toefl')) {
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': {
          'target_user': _targetScore,
          'user_score': 540,
          'score_listening': 54,
          'score_structure': 52,
          'score_reading': 56,
        },
      }));
    }

    if (path.endsWith('/get-all-paket/full-test')) {
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': [
          {
            'id': 'ft-1',
            'name_packet': 'Full Test Practice 1',
            'akurasi': 75,
            'question_count': 4,
            'status_test': _completedPacketIds.contains('ft-1'),
          },
          {
            'id': 'ft-2',
            'name_packet': 'Full Test Practice 2',
            'akurasi': 0,
            'question_count': 4,
            'status_test': _completedPacketIds.contains('ft-2'),
          },
        ],
      }));
    }

    if (path.endsWith('/get-all-paket/mini-test')) {
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': [
          {
            'id': 'mt-1',
            'name_packet': 'Mini Test Grammar & Reading 1',
            'akurasi': 75,
            'question_count': 4,
            'status_test': _completedPacketIds.contains('mt-1'),
          },
          {
            'id': 'mt-2',
            'name_packet': 'Mini Test Grammar & Reading 2',
            'akurasi': 0,
            'question_count': 4,
            'status_test': _completedPacketIds.contains('mt-2'),
          },
        ],
      }));
    }

    if (path.contains('/get-pakets/')) {
      final packetId = path.split('/').last;
      final isMini = packetId.startsWith('mt-');
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': {
          'id': packetId,
          'name_packet': isMini ? 'Mini Test ($packetId)' : 'Full Test ($packetId)',
          'questions': _sampleQuestions(),
        },
      }));
    }

    if (path.contains('/submit-paket/') || path.contains('/retake-test/')) {
      final packetId = path.split('/').last;
      final answersList = body['answers'];
      final saved = <String, String>{};
      if (answersList is List) {
        for (final item in answersList) {
          if (item is Map) {
            final qId = item['question_id']?.toString() ?? '';
            final ans = item['answer']?.toString() ?? '';
            if (qId.isNotEmpty) saved[qId] = ans;
          }
        }
      }
      _submittedPacketAnswers[packetId] = saved;
      _completedPacketIds.add(packetId);
      return handler.resolve(_ok(options, {'code': 200, 'success': true}));
    }

    if (path.contains('/answer/users/')) {
      final packetId = path.split('/').last;
      final saved = _submittedPacketAnswers[packetId] ??
          {
            'q-1': 'will announce',
            'q-2': 'were',
            'q-3': 'Through shade and evapotranspiration',
            'q-4': 'Lower property taxes',
          };
      final questions = _sampleQuestions();
      final answers = questions.map((q) {
        final qId = q['id'] as String;
        final userAns = saved[qId] ?? '';
        final keyAns = q['key_question'] as String;
        return {
          'question_id': qId,
          'question': q['question'],
          'key_question': keyAns,
          'type_question': q['type_question'],
          'correct': userAns == keyAns,
          'answer_user': userAns,
          'nested_question_id': q['nested_question_id'],
          'nested_question': q['nested_question'],
          'multiple_choices': q['multiple_choices'],
          'bookmark': _bookmarkedIds.contains(qId),
          'nama_packet': 'Practice ($packetId)',
        };
      }).toList();
      return handler.resolve(_ok(options, {'code': 200, 'data': answers}));
    }

    if (path.contains('/get-score/')) {
      final packetId = path.split('/').last;
      final saved = _submittedPacketAnswers[packetId] ??
          {
            'q-1': 'will announce',
            'q-2': 'were',
            'q-3': 'Through shade and evapotranspiration',
            'q-4': 'Lower property taxes',
          };
      final questions = _sampleQuestions();
      int correctAll = 0;
      int correctStruct = 0;
      int totalStruct = 0;
      int correctRead = 0;
      int totalRead = 0;
      int answered = 0;
      for (final q in questions) {
        final qId = q['id'] as String;
        final ans = saved[qId] ?? '';
        if (ans.isNotEmpty) answered++;
        final isCorrect = ans == q['key_question'];
        if (isCorrect) correctAll++;
        if (q['type_question'] == 'Structure') {
          totalStruct++;
          if (isCorrect) correctStruct++;
        } else if (q['type_question'] == 'Reading') {
          totalRead++;
          if (isCorrect) correctRead++;
        }
      }
      final pct = ((correctAll / questions.length) * 100).round();
      final toeflScore = 310 + ((correctAll / questions.length) * 367).round();
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': {
          'id': packetId,
          'score': pct,
          'score_toefl': toeflScore,
          'correct_question_all': correctAll,
          'total_question_all': questions.length,
          'correct_question_listening_all': 0,
          'total_question_listening_all': 0,
          'listening_part_a_correct': 0,
          'total_question_listening_part_a': 0,
          'accuracy_listening_part_a': 0,
          'correct_question_listening_part_b': 0,
          'total_question_listening_part_b': 0,
          'accuracy_listening_part_b': 0,
          'correct_question_listening_part_c': 0,
          'total_question_listening_part_c': 0,
          'accuracy_listening_part_c': 0,
          'correct_question_structure_all': correctStruct,
          'total_question_structure_all': totalStruct,
          'correct_question_structure_part_a': correctStruct,
          'total_question_structure_part_a': totalStruct,
          'accuracy_structure_part_a':
              totalStruct == 0 ? 0 : ((correctStruct / totalStruct) * 100).round(),
          'correct_question_structure_part_b': 0,
          'total_question_structure_part_b': 0,
          'accuracy_structure_part_b': 0,
          'correct_question_reading': correctRead,
          'total_question_reading': totalRead,
          'accuracy_reading':
              totalRead == 0 ? 0 : ((correctRead / totalRead) * 100).round(),
          'target_user': _targetScore,
          'answered_question': answered,
        },
      }));
    }

    // ---------------- BOOKMARKS ----------------
    if (path.contains('/update-bookmark/')) {
      final id = path.split('/').last;
      final isNowBookmarked = !_bookmarkedIds.contains(id);
      if (isNowBookmarked) {
        _bookmarkedIds.add(id);
      } else {
        _bookmarkedIds.remove(id);
      }
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': {'bookmark': isNowBookmarked},
      }));
    }

    if (path.endsWith('/get-all-bookmark')) {
      final list = _sampleQuestions()
          .where((q) => _bookmarkedIds.contains(q['id']))
          .map((q) => {'id': q['id'], 'question': q['question']})
          .toList();
      return handler.resolve(_ok(options, {'code': 200, 'data': list}));
    }

    if (path.contains('/get-bookmark/')) {
      final id = path.split('/').last;
      final q = _sampleQuestions().firstWhere(
        (e) => e['id'] == id,
        orElse: () => _sampleQuestions().first,
      );
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': {
          'id': q['id'],
          'question': q['question'],
          'key_answer': q['key_question'],
          'correct': true,
          'nested_question': q['nested_question'],
          'multiple_choices': q['multiple_choices'],
          'answer_user': q['key_question'],
        },
      }));
    }

    // ---------------- LEARNING PATH, QUIZZES & GAMES ----------------
    if (path.endsWith('/foryou')) {
      return handler.resolve(_ok(options, {'code': 200, 'data': _allQuizzes()}));
    }

    if (path.endsWith('/quiztypes')) {
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': [
          {'quiz_type_id': 'qt-1', 'quiz_type_name': 'Vocabulary', 'quiz_count': 2},
          {'quiz_type_id': 'qt-2', 'quiz_type_name': 'Listening', 'quiz_count': 2},
          {'quiz_type_id': 'qt-3', 'quiz_type_name': 'Grammar', 'quiz_count': 2},
          {'quiz_type_id': 'qt-4', 'quiz_type_name': 'Reading', 'quiz_count': 2},
        ],
      }));
    }

    if (path.contains('/quiztypes/')) {
      final typeId = path.split('/').last;
      final filtered = _allQuizzes().where((q) => q['quiz_type_id'] == typeId).toList();
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': filtered.isEmpty ? [_allQuizzes().first] : filtered,
      }));
    }

    if (path.contains('/quizs/')) {
      final id = path.split('/').last;
      return handler.resolve(_ok(options, {'code': 200, 'data': _findQuiz(id)}));
    }

    if (path.endsWith('/games')) {
      final q1 = _findQuiz('quiz-1');
      final q3 = _findQuiz('quiz-3');
      final q4 = _findQuiz('quiz-4');
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': [
          {
            '_id': 'game-lvl-1',
            'level': 1,
            'title': 'Beginner Trail',
            'description': 'Master foundational TOEFL vocabulary and grammar.',
            'game_list': [
              {
                '_id': 'gs-1',
                'game_id': 'game-lvl-1',
                'quiz_id': 'quiz-1',
                'quiz': q1,
                'game_claim': [
                  {
                    '_id': 'claim-gs-1',
                    'game_set_id': 'gs-1',
                    'user_id': 'user-1',
                    'is_completed': true,
                  }
                ],
              },
              {
                '_id': 'gs-2',
                'game_id': 'game-lvl-1',
                'quiz_id': 'quiz-3',
                'quiz': q3,
                'game_claim': [],
              },
            ],
          },
          {
            '_id': 'game-lvl-2',
            'level': 2,
            'title': 'Academic Challenge',
            'description': 'Sharpen reading comprehension and sentence structure.',
            'game_list': [
              {
                '_id': 'gs-3',
                'game_id': 'game-lvl-2',
                'quiz_id': 'quiz-4',
                'quiz': q4,
                'game_claim': [],
              },
            ],
          },
        ],
      }));
    }

    if (path.endsWith('/gameclaims') ||
        path.endsWith('/gameclaims/') ||
        path.endsWith('/quizclaims')) {
      final targetId = (body['quiz_id'] ?? body['game_set_id'] ?? 'quiz-1').toString();
      final quizId = targetId == 'gs-2'
          ? 'quiz-3'
          : targetId == 'gs-3'
              ? 'quiz-4'
              : targetId.startsWith('quiz-')
                  ? targetId
                  : 'quiz-1';
      final claimId = 'claim-$quizId';
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': {
          'claimId': claimId,
          'user_answer': _claimAnswers[claimId] ?? [],
          'quiz': _findQuiz(quizId),
        },
      }));
    }

    if (path.contains('/gameclaims/') || path.contains('/quizclaims/')) {
      final claimId = path.split('/').last;
      final quizId = claimId.replaceFirst('claim-', '');
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': {
          'claimId': claimId,
          'user_answer': _claimAnswers[claimId] ?? [],
          'quiz': _findQuiz(quizId),
        },
      }));
    }

    if (path.endsWith('/gameanswer') || path.endsWith('/quizanswer')) {
      final claimId = (body['game_claim_id'] ?? body['quiz_claim_id'] ?? 'claim-quiz-1').toString();
      final contentId = (body['quiz_content_id'] ?? '').toString();
      final optionId = (body['quiz_option_id'] ?? '').toString();
      final list = _claimAnswers.putIfAbsent(claimId, () => []);
      list.removeWhere((e) => e['quiz_content_id'] == contentId);
      final isRight = optionId.endsWith('a');
      list.add({
        '_id': 'ans-${list.length + 1}',
        'user_id': 'user-1',
        'quiz_option_id': optionId,
        'quiz_content_id': contentId,
        'created_at': DateTime.now().toIso8601String(),
        'score': isRight ? 50 : 0,
      });
      return handler.resolve(_ok(options, {'code': 200, 'data': true}));
    }

    if (path.endsWith('/quizgameresult')) {
      final claimId = (body['claim_id'] ?? 'claim-quiz-1').toString();
      final answers = _claimAnswers[claimId] ?? [];
      final total = answers.isEmpty ? 2 : answers.length;
      final benar = answers.where((e) => (e['score'] as num) > 0).length;
      final score = total == 0 ? 0 : ((benar / total) * 100).round();
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': {'total': total, 'benar': benar, 'score': score},
      }));
    }

    // ---------------- LEADERBOARD & MINIGAMES ----------------
    if (path.endsWith('/leaderboard')) {
      final topScores = _users
          .map((u) => {
                'user_id': u['id'],
                'user': {
                  'name': u['id'] == 'user-1' ? _userName : u['name'],
                  'rank': u['rank'],
                },
                'total_score': u['total_score'],
                'game_score': u['game_score'],
                'quiz_score': u['quiz_score'],
              })
          .toList();
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': {
          'user': {'_id': 'user-1'},
          'top_scores': topScores,
        },
      }));
    }

    if (path.contains('/user-rank')) {
      final segments = path.split('/').where((s) => s.isNotEmpty).toList();
      final userId = segments.last == 'user-rank' ? 'user-1' : segments.last;
      final found = _users.firstWhere(
        (u) => u['id'] == userId,
        orElse: () => _users.first,
      );
      return handler.resolve(_ok(options, {
        'code': 200,
        'data': {
          'name': found['id'] == 'user-1' ? _userName : found['name'],
          'rank': found['rank'],
        },
      }));
    }

    if (path.contains('/minigames/user-history')) {
      return handler.resolve(_ok(options, {'code': 200, 'data': _gameHistory}));
    }

    if (path.contains('/minigames/')) {
      final gameName = path.split('/').last.replaceAll('-', ' ').replaceAll('=', ' ');
      final score = body['score'] is num
          ? (body['score'] as num).toDouble()
          : (body['is_true'] == true ? 100.0 : 0.0);
      _gameHistory.insert(0, {
        '_id': 'hist-${_gameHistory.length + 1}',
        'user_id': 'user-1',
        'game_name': gameName,
        'game_type': 'Practice',
        'score': score,
      });
      return handler.resolve(_ok(options, {'code': 200, 'data': true}));
    }

    // Fallback for any other endpoint
    return handler.resolve(_ok(options, {'code': 200, 'success': true, 'data': {}}));
  }
}
