import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:macro_kit/macro_kit.dart';
import 'package:pubspec_parse/pubspec_parse.dart';

part 'gen/pub_repository.g.dart';

class PubRepository {
  PubRepository() {
    _configureDio();
  }

  static const _host = 'pub.dartlang.org';
  final dio = Dio();

  Future<List<Package>> getPackages({required int page, CancelToken? cancelToken}) async {
    final uri = Uri.https(_host, 'api/packages', <String, String>{'page': '$page'});

    final response = await dio.getUri<Map<String, Object?>>(uri, cancelToken: cancelToken);

    final packagesResponse = PubPackagesResponseData.fromJson(response.data!);
    return packagesResponse.packages;
  }

  Future<List<SearchPackage>> searchPackages({
    required int page,
    required String search,
    CancelToken? cancelToken,
  }) async {
    final uri = Uri.https(_host, 'api/search', <String, String>{'page': '$page', 'q': search});
    // Returns {packages: [{ package: string }]}
    final response = await dio.getUri<Map<String, Object?>>(uri, cancelToken: cancelToken);

    final packagesResponse = PubSearchResponseData.fromJson(response.data!);
    return packagesResponse.packages;
  }

  Future<Package> getPackageDetails({required String packageName, CancelToken? cancelToken}) async {
    final uri = Uri.https(_host, 'api/packages/$packageName');

    final response = await dio.getUri<Map<String, Object?>>(uri, cancelToken: cancelToken);

    final packageResponse = PackageData.fromJson(response.data!);
    return packageResponse;
  }

  Future<PackageMetricsScore> getPackageMetrics({required String packageName, CancelToken? cancelToken}) async {
    final uri = Uri.https(_host, 'api/packages/$packageName/metrics');

    final responseFuture = dio.getUri<Map<String, Object?>>(uri, cancelToken: cancelToken);

    final likesUri = Uri.https(_host, 'api/packages/$packageName/likes');

    /// Although the metrics request does include the likes count, it seems that
    /// the server caches the response for a long period of time.
    /// For the same of "http polling" showcase, we're separately fetching the likes
    /// count
    final likesResponseFuture = dio.getUri<Map<String, Object?>>(likesUri, cancelToken: cancelToken);

    final metricsResponse = PackageMetricsResponseData.fromJson((await responseFuture).data!);
    return metricsResponse.score.copyWith(likeCount: (await likesResponseFuture).data!['likes']! as int);
  }

  Future<void> like({required String packageName, CancelToken? cancelToken}) async {
    final uri = Uri.https(_host, 'api/account/likes/$packageName');

    await dio.putUri<void>(
      uri,
      cancelToken: cancelToken,
      options: Options(headers: <String, String>{'authorization': userToken}),
    );
  }

  Future<void> unlike({required String packageName, CancelToken? cancelToken}) async {
    final uri = Uri.https(_host, 'api/account/likes/$packageName');

    await dio.deleteUri<void>(
      uri,
      cancelToken: cancelToken,
      options: Options(headers: <String, String>{'authorization': userToken}),
    );
  }

  Future<List<String>> getLikedPackages({CancelToken? cancelToken}) async {
    final uri = Uri.https(_host, 'api/account/likes');

    final response = await dio.getUri<Map<String, Object?>>(
      uri,
      cancelToken: cancelToken,
      options: Options(headers: <String, String>{'authorization': userToken}),
    );

    final packageResponse = LikedPackagesResponseData.fromJson(response.data!);
    return packageResponse.likedPackages.map((e) => e.package).toList();
  }

  void _configureDio() {
    if (kIsWeb) {
      dio.interceptors.add(PubProxyInterceptor());
    }
  }
}

const userToken = '';

@dataClassMacro
class PackageMetricsScore with PackageMetricsScoreData {
  PackageMetricsScore({
    required this.grantedPoints,
    required this.maxPoints,
    required this.likeCount,
    required this.tags,
  });

  final int grantedPoints;
  final int maxPoints;
  final int likeCount;
  final List<String> tags;
}

@dataClassMacro
class PackageMetricsResponse with PackageMetricsResponseData {
  PackageMetricsResponse({required this.score});

  final PackageMetricsScore score;
}

@dataClassMacro
class PackageDetails with PackageDetailsData {
  PackageDetails({required this.version, required this.pubspec});

  final String version;

  @JsonKey(fromJson: pubSpecFromJson, toJson: pubSpecToJson)
  final Pubspec pubspec;

  static Pubspec pubSpecFromJson(Map<String, dynamic> json) => Pubspec.fromJson(json);

  static Object? pubSpecToJson(Pubspec pubspec) => pubspec;
}

@dataClassMacro
class Package with PackageData {
  Package({required this.name, required this.latest});

  final String name;
  final PackageDetails latest;
}

@dataClassMacro
class LikedPackage with LikedPackageData {
  LikedPackage({required this.package, required this.liked});

  final String package;
  final bool liked;
}

@dataClassMacro
class LikedPackagesResponse with LikedPackagesResponseData {
  LikedPackagesResponse({required this.likedPackages});

  final List<LikedPackage> likedPackages;
}

@dataClassMacro
class PubPackagesResponse with PubPackagesResponseData {
  PubPackagesResponse({required this.packages});

  final List<Package> packages;
}

@dataClassMacro
class SearchPackage with SearchPackageData {
  SearchPackage({required this.package});

  final String package;
}

@dataClassMacro
class PubSearchResponse with PubSearchResponseData {
  PubSearchResponse({required this.packages});

  final List<SearchPackage> packages;
}

// A custom interceptor that proxies requests to a cors-proxy server
// in order to workaround the CORS issue on web platform.
class PubProxyInterceptor extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    super.onRequest(options.copyWith(path: 'https://api.codetabs.com/v1/proxy/?quest=${options.path}'), handler);
  }
}
