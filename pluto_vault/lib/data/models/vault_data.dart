class VaultData {
  final List<dynamic> portfolios;
  final List<dynamic> sips;

  const VaultData({
    required this.portfolios,
    required this.sips,
  });

  Map<String, dynamic> toJson() {
    return {
      'version': 1,
      'portfolios': portfolios,
      'sips': sips,
    };
  }

  factory VaultData.fromJson(Map<String, dynamic> json) {
    return VaultData(
      portfolios: json['portfolios'] as List<dynamic>? ?? [],
      sips: json['sips'] as List<dynamic>? ?? [],
    );
  }
}
