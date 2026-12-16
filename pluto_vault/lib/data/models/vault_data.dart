class VaultData {
  static const int schemaVersion = 1;

  final List<dynamic> portfolios;
  final List<dynamic> sips;

  const VaultData({required this.portfolios, required this.sips});

  Map<String, dynamic> toJson() {
    return {'version': schemaVersion, 'portfolios': portfolios, 'sips': sips};
  }

  factory VaultData.fromJson(Map<String, dynamic> json) {
    final version = json['version'];
    final portfolios = json['portfolios'];
    final sips = json['sips'];
    if (version is! int ||
        version != schemaVersion ||
        json.length != 3 ||
        portfolios is! List<dynamic> ||
        sips is! List<dynamic>) {
      throw const FormatException(
        'Unsupported or malformed primary vault payload.',
      );
    }
    return VaultData(portfolios: portfolios, sips: sips);
  }
}
