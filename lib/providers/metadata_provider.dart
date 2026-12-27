import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../data/services/metadata_source.dart';
import '../data/services/metadata_sources.dart';

final metadataHttpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// One shared registry per app so all lookups honor each site's request pacing.
final metadataRegistryProvider = Provider<MetadataRegistry>((ref) {
  return builtInMetadataSources(ref.watch(metadataHttpClientProvider));
});
