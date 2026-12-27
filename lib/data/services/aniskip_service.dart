import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../core/logger.dart';

class SkipInterval {
  final String type; 
  final double startTime;
  final double endTime;

  SkipInterval({required this.type, required this.startTime, required this.endTime});
}

class AniSkipService {
  Future<List<SkipInterval>> getSkipTimes(int malId, int episodeNumber) async {
    try {
      // episodeLength=0 makes AniSkip ignore release-specific duration differences.
      final url = Uri.parse('https://api.aniskip.com/v2/skip-times/$malId/$episodeNumber?types=op&types=ed&episodeLength=0');
      
      // Public APIs may reject requests without a User-Agent.
      final response = await http.get(url, headers: {
        'User-Agent': 'NekaidoPro/1.0',
      }).timeout(const Duration(seconds: 5));

      // Log non-200 responses for diagnostics.
      if (response.statusCode != 200) {
        AppLog.warning(
          'AniSkip returned an unexpected HTTP status.',
          event: 'aniskip.http.unexpected.status',
          source: 'aniskip_service',
          data: {
            'statusCode': response.statusCode,
            'malId': malId,
            'episode': episodeNumber,
          },
        );
        return[];
      }

      final data = jsonDecode(response.body);
      if (data['found'] != true) return[];

      List<SkipInterval> intervals = [];
      for (var result in data['results']) {
        final interval = result['interval'];
        intervals.add(SkipInterval(
          type: result['skipType'],
          startTime: (interval['startTime'] as num).toDouble(),
          endTime: (interval['endTime'] as num).toDouble(),
        ));
      }
      
      AppLog.info(
        'Fetched AniSkip intervals.',
        event: 'aniskip.intervals.fetched',
        source: 'aniskip_service',
        data: {
          'malId': malId,
          'episode': episodeNumber,
          'intervalCount': intervals.length,
        },
      );
      return intervals;
    } catch (error, stack) {
      AppLog.error(
        'Failed to fetch AniSkip intervals.',
        event: 'aniskip.fetch.failed',
        source: 'aniskip_service',
        data: {'malId': malId, 'episode': episodeNumber},
        error: error,
        stackTrace: stack,
      );
      return[];
    }
  }
}