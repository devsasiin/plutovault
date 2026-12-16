class VaultEnvelope {
  final int formatVersion;
  final String? purpose;
  final String kdfAlgorithm;
  final int kdfMemory;
  final int kdfIterations;
  final int kdfParallelism;
  final String salt;
  final String encryptionAlgorithm;
  final String nonce;
  final String authenticationTag;
  final String cipherText;

  const VaultEnvelope({
    required this.formatVersion,
    this.purpose,
    required this.kdfAlgorithm,
    required this.kdfMemory,
    required this.kdfIterations,
    required this.kdfParallelism,
    required this.salt,
    required this.encryptionAlgorithm,
    required this.nonce,
    required this.authenticationTag,
    required this.cipherText,
  });

  Map<String, dynamic> toJson() => {
    'formatVersion': formatVersion,
    if (purpose != null) 'purpose': purpose,
    'kdf': {
      'algorithm': kdfAlgorithm,
      'memory': kdfMemory,
      'iterations': kdfIterations,
      'parallelism': kdfParallelism,
      'salt': salt,
    },
    'encryption': {
      'algorithm': encryptionAlgorithm,
      'nonce': nonce,
      'authenticationTag': authenticationTag,
      'cipherText': cipherText,
    },
  };

  factory VaultEnvelope.fromJson(Map<String, dynamic> json) {
    final version = json['formatVersion'];
    final purpose = json['purpose'];
    final kdf = json['kdf'];
    final encryption = json['encryption'];
    if (version is! int ||
        (json.containsKey('purpose') && purpose is! String) ||
        json.length != (purpose == null ? 3 : 4) ||
        kdf is! Map<String, dynamic> ||
        kdf.length != 5 ||
        encryption is! Map<String, dynamic> ||
        encryption.length != 4) {
      throw const FormatException('Invalid vault envelope structure.');
    }
    return VaultEnvelope(
      formatVersion: version,
      purpose: purpose as String?,
      kdfAlgorithm: _field<String>(kdf, 'algorithm'),
      kdfMemory: _field<int>(kdf, 'memory'),
      kdfIterations: _field<int>(kdf, 'iterations'),
      kdfParallelism: _field<int>(kdf, 'parallelism'),
      salt: _field<String>(kdf, 'salt'),
      encryptionAlgorithm: _field<String>(encryption, 'algorithm'),
      nonce: _field<String>(encryption, 'nonce'),
      authenticationTag: _field<String>(encryption, 'authenticationTag'),
      cipherText: _field<String>(encryption, 'cipherText'),
    );
  }

  static T _field<T>(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! T) {
      throw const FormatException('Invalid vault envelope field.');
    }
    return value;
  }
}
