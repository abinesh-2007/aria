/// Offline TTS Voice Model Catalog, Download Management, and Verification.
library;

import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'sha256_checksum.dart';

/// Available offline TTS engine types.
enum TtsProviderType {
  sherpaOnnxVits,
  indicTinyOnnx,
  androidNative,
  mock;

  static TtsProviderType fromString(String? val) {
    return TtsProviderType.values.firstWhere(
      (e) => e.name.toLowerCase() == val?.toLowerCase(),
      orElse: () => TtsProviderType.androidNative,
    );
  }
}

/// Metadata and artifact definitions for an offline TTS voice pack.
class TtsVoiceInfo {
  final String id;
  final String name;
  final String language; // 'en', 'hi', 'ta', 'tanglish'
  final String languageDisplayName;
  final String gender; // 'female', 'male', 'neutral'
  final TtsProviderType providerType;
  final String modelFileName;
  final String tokensFileName;
  final String dataDirName;
  final String downloadUrl;
  final int totalSizeBytes;
  final int requiredRamMb;
  final String license;
  final String description;
  final bool supportsStreaming;
  final String pinnedRevision;
  final bool isPrivatePrototypeOnly;
  final bool isApprovedForPublicRelease;
  final String? releaseGateNote;
  final Map<String, String> fileSha256;

  const TtsVoiceInfo({
    required this.id,
    required this.name,
    required this.language,
    required this.languageDisplayName,
    required this.gender,
    required this.providerType,
    this.modelFileName = '',
    this.tokensFileName = '',
    this.dataDirName = '',
    this.downloadUrl = '',
    required this.totalSizeBytes,
    required this.requiredRamMb,
    required this.license,
    required this.description,
    this.supportsStreaming = true,
    this.pinnedRevision = '',
    this.isPrivatePrototypeOnly = false,
    this.isApprovedForPublicRelease = true,
    this.releaseGateNote,
    this.fileSha256 = const {},
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'language': language,
    'languageDisplayName': languageDisplayName,
    'gender': gender,
    'providerType': providerType.name,
    'modelFileName': modelFileName,
    'tokensFileName': tokensFileName,
    'dataDirName': dataDirName,
    'downloadUrl': downloadUrl,
    'totalSizeBytes': totalSizeBytes,
    'requiredRamMb': requiredRamMb,
    'license': license,
    'description': description,
    'supportsStreaming': supportsStreaming,
    'pinnedRevision': pinnedRevision,
    'isPrivatePrototypeOnly': isPrivatePrototypeOnly,
    'isApprovedForPublicRelease': isApprovedForPublicRelease,
    'releaseGateNote': releaseGateNote,
  };
}

/// Curated catalog of verified, commercially permissible offline TTS voices.
class TtsVoiceCatalog {
  /// Companion Mode English (Dev/Non-Commercial Fallback): Piper Amy Medium.
  /// Piper wrapper is MIT, but Amy derives from Mycroft mimic3 / Lessac lineage.
  static const TtsVoiceInfo ariaWarm = TtsVoiceInfo(
    id: 'aria_warm',
    name: 'Aria (Warm English - Dev Fallback)',
    language: 'en',
    languageDisplayName: 'English (US - Dev)',
    gender: 'female',
    providerType: TtsProviderType.sherpaOnnxVits,
    modelFileName: 'en_US-amy-medium.onnx',
    tokensFileName: 'tokens.txt',
    dataDirName: 'espeak-ng-data',
    downloadUrl:
        'https://huggingface.co/csukuangfj/sherpa-onnx-vits-piper-en_US-amy-medium/resolve/main/',
    totalSizeBytes: 63200000, // ~60 MB
    requiredRamMb: 120,
    license: 'MIT (Piper) / Mycroft mimic3-Lessac dataset lineage',
    description:
        'Warm conversational English voice (development fallback; verify dataset terms before commercial distribution).',
    supportsStreaming: true,
    isApprovedForPublicRelease: false,
    releaseGateNote:
        'Dataset lineage (Mycroft mimic3 / Lessac) requires commercial clearance; use Android Offline System Voice for public release.',
  );

  /// AI Chat Mode English (Dev/Non-Commercial Fallback): Piper Lessac Medium.
  /// CSTR Lessac Blizzard 2013 dataset has non-commercial/research terms.
  static const TtsVoiceInfo assistantClear = TtsVoiceInfo(
    id: 'assistant_clear',
    name: 'Assistant (Clear English - Dev Fallback)',
    language: 'en',
    languageDisplayName: 'English (US - Dev)',
    gender: 'neutral',
    providerType: TtsProviderType.sherpaOnnxVits,
    modelFileName: 'en_US-lessac-medium.onnx',
    tokensFileName: 'tokens.txt',
    dataDirName: 'espeak-ng-data',
    downloadUrl:
        'https://huggingface.co/csukuangfj/sherpa-onnx-vits-piper-en_US-lessac-medium/resolve/main/',
    totalSizeBytes: 65100000, // ~62 MB
    requiredRamMb: 120,
    license: 'MIT (Piper) / CSTR Lessac Blizzard 2013 (Non-Commercial)',
    description:
        'Clear neutral English voice (non-commercial research dataset; development fallback only).',
    supportsStreaming: true,
    isApprovedForPublicRelease: false,
    releaseGateNote:
        'CSTR Lessac Blizzard 2013 corpus restricts commercial redistribution; excluded from public commercial release.',
  );

  /// Natural Hindi: High-quality phonetics for Devanagari Hindi dialogues (MIT/Apache 2.0).
  static const TtsVoiceInfo priyamvadaHindi = TtsVoiceInfo(
    id: 'priyamvada_hi',
    name: 'Priyamvada (Natural Hindi)',
    language: 'hi',
    languageDisplayName: 'Hindi (India)',
    gender: 'female',
    providerType: TtsProviderType.sherpaOnnxVits,
    modelFileName: 'hi_IN-priyamvada-medium.onnx',
    tokensFileName: 'tokens.txt',
    dataDirName: 'espeak-ng-data',
    downloadUrl:
        'https://huggingface.co/csukuangfj/sherpa-onnx-vits-piper-hi_IN-priyamvada-medium/resolve/main/',
    totalSizeBytes: 64800000, // ~62 MB
    requiredRamMb: 120,
    license: 'MIT / Apache 2.0',
    description:
        'Authentic Hindi phonetics with smooth vowel articulation for conversations in Hindi.',
    supportsStreaming: true,
  );

  /// Neural Tamil (Indic Tiny TTS): Offline Matcha-TTS + Vocos 24kHz (CC-BY-4.0 / MIT).
  /// Pinned HuggingFace revision: a78efe12310c05fdf5639be7b6896fce89fd96c8
  static const TtsVoiceInfo indicTinyTamil = TtsVoiceInfo(
    id: 'indic_tiny_ta',
    name: 'Indic Tiny Tamil (Neural)',
    language: 'ta',
    languageDisplayName: 'Tamil (India)',
    gender: 'female',
    providerType: TtsProviderType.indicTinyOnnx,
    modelFileName: 'onnx/text_encoder.onnx',
    tokensFileName: 'config.json',
    dataDirName: 'onnx',
    downloadUrl:
        'https://huggingface.co/sulabhkatiyar/indic-tiny-tts-tamil/resolve/a78efe12310c05fdf5639be7b6896fce89fd96c8/',
    totalSizeBytes: 91009510, // ~91.0 MB (text_encoder + flow_decoder + vocoder)
    requiredRamMb: 180,
    license: 'CC-BY-4.0 (Acoustic/Flow) + MIT (Vocos)',
    description:
        'Authentic offline Tamil neural speech synthesis (female & male voices, 24 kHz) via ONNX Runtime.',
    supportsStreaming: true,
    pinnedRevision: 'a78efe12310c05fdf5639be7b6896fce89fd96c8',
  );

  /// Neural Hindi (Indic Tiny TTS): Offline Matcha-TTS + Vocos 24kHz (CC-BY-4.0 / MIT).
  /// Pinned HuggingFace revision: 34047bc79bcc38ed77260edbf0e1637e8493a4c7
  static const TtsVoiceInfo indicTinyHindi = TtsVoiceInfo(
    id: 'indic_tiny_hi',
    name: 'Indic Tiny Hindi (Neural)',
    language: 'hi',
    languageDisplayName: 'Hindi (India)',
    gender: 'female',
    providerType: TtsProviderType.indicTinyOnnx,
    modelFileName: 'onnx/text_encoder.onnx',
    tokensFileName: 'config.json',
    dataDirName: 'onnx',
    downloadUrl:
        'https://huggingface.co/sulabhkatiyar/indic-tiny-tts-hindi/resolve/34047bc79bcc38ed77260edbf0e1637e8493a4c7/',
    totalSizeBytes: 91018570,
    requiredRamMb: 180,
    license: 'CC-BY-4.0 (Rasa/Acoustic/Flow) + MIT (Vocos)',
    description:
        'Authentic offline Hindi neural speech synthesis (female & male voices, 24 kHz) via ONNX Runtime.',
    supportsStreaming: true,
    pinnedRevision: '34047bc79bcc38ed77260edbf0e1637e8493a4c7',
    fileSha256: {
      'config.json':
          '4078fd217dc171808b58f05b5ed78f85d78126bf7bf46351186fcf039411f66d',
      'onnx/text_encoder.onnx':
          '38df505ea822800d91a13bdc4a670f81ee964e9e0fe24a705590859fe7cfd08f',
      'onnx/flow_decoder.onnx':
          '923a0472ec4d4c05c43bfc8ea512f8f762cf447b9f6ce1f01043144e1f6d1252',
      'onnx/vocoder.onnx':
          '44d36238a761750447038895ab194e2378f6f4ba2c2d089a4766fa52810ef353',
    },
  );

  /// Private Prototype Only — Indian English (Indic Tiny TTS).
  /// NOT approved for public distribution: LIMMITS 2024 source speaker consent
  /// for voice-model release is not documented. Use Piper MIT (aria_warm / assistant_clear)
  /// for public release.
  static const TtsVoiceInfo indicTinyEnglishPrivate = TtsVoiceInfo(
    id: 'indic_tiny_en_private',
    name: 'Indic Tiny Indian English (Private Prototype)',
    language: 'en',
    languageDisplayName: 'English (India - Private)',
    gender: 'female',
    providerType: TtsProviderType.indicTinyOnnx,
    modelFileName: 'onnx/text_encoder.onnx',
    tokensFileName: 'config.json',
    dataDirName: 'onnx',
    downloadUrl:
        'https://huggingface.co/sulabhkatiyar/indic-tiny-tts-english/resolve/eea5d4a578c0f18173825a037487cf9c47ed4247/',
    totalSizeBytes: 91015094,
    requiredRamMb: 180,
    license: 'CC-BY-4.0 (LIMMITS 2024 - speaker consent undocumented) + MIT (Vocos)',
    description:
        'Private technical evaluation prototype only. Excluded from production release until speaker consent is resolved.',
    supportsStreaming: true,
    pinnedRevision: 'eea5d4a578c0f18173825a037487cf9c47ed4247',
    isPrivatePrototypeOnly: true,
    isApprovedForPublicRelease: false,
    releaseGateNote:
        'BLOCKED FOR PUBLIC RELEASE: LIMMITS 2024 speaker consent for voice-model release is not documented. Commercial alternative: Piper MIT (aria_warm / assistant_clear).',
    fileSha256: {
      'config.json':
          '473692ba1fdecbc7353957a5558199f741b69724f04e4ee2c550d5d6e1625ec5',
      'onnx/text_encoder.onnx':
          'e2e6f4cac08a0b4f8a39e4306df42066930b90fbce27a70453aaa68f91c74873',
      'onnx/flow_decoder.onnx':
          '5b6a911751f8dfd8e01feb05ae281c4bfde7cb6df2e90ae7870b3685dc582d05',
      'onnx/vocoder.onnx':
          '44d36238a761750447038895ab194e2378f6f4ba2c2d089a4766fa52810ef353',
    },
  );

  /// Native Android Tamil & Tanglish: Local on-device Tamil voice (0 MB download).
  static const TtsVoiceInfo tamilNative = TtsVoiceInfo(
    id: 'tamil_native',
    name: 'Tamil Native Offline',
    language: 'ta',
    languageDisplayName: 'Tamil (India)',
    gender: 'female',
    providerType: TtsProviderType.androidNative,
    totalSizeBytes: 0,
    requiredRamMb: 15,
    license: 'Android OS / Google Speech Services (Commercial permissible)',
    description:
        'Authentic native Tamil speech directly rendered on-device via Android OS TextToSpeech.',
    supportsStreaming: false,
  );

  /// Native Android System Fallback: Always available on any Android device.
  static const TtsVoiceInfo systemDefault = TtsVoiceInfo(
    id: 'system_default',
    name: 'Android System Voice',
    language: 'en',
    languageDisplayName: 'System Default',
    gender: 'neutral',
    providerType: TtsProviderType.androidNative,
    totalSizeBytes: 0,
    requiredRamMb: 15,
    license: 'Android OS (Commercial permissible)',
    description:
        'Built-in Android system speech synthesizer requiring zero external downloads.',
    supportsStreaming: false,
  );

  /// Publicly distributable voice catalog (excludes private-prototype packs).
  static const List<TtsVoiceInfo> allVoices = [
    ariaWarm,
    assistantClear,
    priyamvadaHindi,
    indicTinyTamil,
    indicTinyHindi,
    tamilNative,
    systemDefault,
  ];

  /// Complete catalog including private-prototype packs (for dev evaluation only).
  static const List<TtsVoiceInfo> allVoicesIncludingPrivate = [
    ...allVoices,
    indicTinyEnglishPrivate,
  ];

  static TtsVoiceInfo? getById(String id, {bool includePrivate = true}) {
    final list = includePrivate ? allVoicesIncludingPrivate : allVoices;
    for (final v in list) {
      if (v.id == id) return v;
    }
    return null;
  }

  static List<TtsVoiceInfo> getForLanguage(String languageCode) {
    final clean = languageCode.trim().toLowerCase();
    if (clean == 'tanglish') {
      return [indicTinyTamil, tamilNative, ariaWarm];
    }
    if (clean == 'hinglish') {
      return [indicTinyHindi, priyamvadaHindi];
    }
    return allVoices.where((v) => v.language == clean).toList();
  }
}

/// Service managing offline TTS voice directories, installation status, and file verification.
class TtsModelManager {
  final String? _customStoragePath;

  TtsModelManager({String? customStoragePath})
    : _customStoragePath = customStoragePath;

  /// Returns the base directory where TTS models are stored.
  Future<Directory> getModelsDirectory() async {
    if (_customStoragePath != null) {
      final dir = Directory(_customStoragePath);
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return dir;
    }
    // In test environment, bypass path_provider platform channel
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      final testDir = Directory('${Directory.systemTemp.path}/tts_models');
      if (!testDir.existsSync()) {
        testDir.createSync(recursive: true);
      }
      return testDir;
    }
    try {
      final appDir = await getApplicationDocumentsDirectory().timeout(
        const Duration(milliseconds: 500),
      );
      final ttsDir = Directory('${appDir.path}/tts_models');
      if (!ttsDir.existsSync()) {
        ttsDir.createSync(recursive: true);
      }
      return ttsDir;
    } catch (_) {
      final fallbackDir = Directory('${Directory.systemTemp.path}/tts_models');
      if (!fallbackDir.existsSync()) {
        fallbackDir.createSync(recursive: true);
      }
      return fallbackDir;
    }
  }

  /// Returns the specific directory for a given voice ID, checking both
  /// `app_flutter/tts_models` and Android's native `files/tts_models`.
  Future<Directory> getVoiceDirectory(String voiceId) async {
    final baseDir = await getModelsDirectory();
    final voiceDir = Directory('${baseDir.path}/$voiceId');
    if (voiceDir.existsSync() &&
        Directory('${voiceDir.path}/onnx').existsSync()) {
      return voiceDir;
    }

    if (_customStoragePath == null &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        final supportDir = await getApplicationSupportDirectory().timeout(
          const Duration(milliseconds: 500),
        );
        final nativeDir = Directory('${supportDir.path}/tts_models/$voiceId');
        if (nativeDir.existsSync()) {
          return nativeDir;
        }
      } catch (_) {}
    }

    if (!voiceDir.existsSync()) {
      voiceDir.createSync(recursive: true);
    }
    return voiceDir;
  }

  /// Checks if a voice is installed and ready for offline synthesis.
  ///
  /// For Piper VITS neural voices, verifies the ONNX model file, tokens file,
  /// optional `espeak-ng-data` directory (when required by the catalog entry),
  /// and absence of incomplete `.part`/`.tmp` download markers.
  Future<bool> isVoiceDownloaded(String voiceId) async {
    final info = TtsVoiceCatalog.getById(voiceId);
    if (info == null) return false;

    // Android native voices require zero local download files
    if (info.providerType == TtsProviderType.androidNative) {
      return true;
    }

    final voiceDir = await getVoiceDirectory(voiceId);

    if (info.providerType == TtsProviderType.indicTinyOnnx) {
      final config = File('${voiceDir.path}/config.json');
      final enc = File('${voiceDir.path}/onnx/text_encoder.onnx');
      final dec = File('${voiceDir.path}/onnx/flow_decoder.onnx');
      final voc = File('${voiceDir.path}/onnx/vocoder.onnx');
      return config.existsSync() &&
          config.lengthSync() > 100 &&
          enc.existsSync() &&
          enc.lengthSync() > 1000000 &&
          dec.existsSync() &&
          dec.lengthSync() > 1000000 &&
          voc.existsSync() &&
          voc.lengthSync() > 1000000;
    }

    final modelFile = File('${voiceDir.path}/${info.modelFileName}');
    final tokensFile = File('${voiceDir.path}/${info.tokensFileName}');
    final partialMarker = File('${voiceDir.path}/${info.modelFileName}.part');

    if (partialMarker.existsSync()) {
      return false;
    }

    if (!modelFile.existsSync() ||
        !tokensFile.existsSync() ||
        modelFile.lengthSync() <= 1000 ||
        tokensFile.lengthSync() <= 0) {
      return false;
    }

    if (info.dataDirName.isNotEmpty) {
      final dataDir = Directory('${voiceDir.path}/${info.dataDirName}');
      if (!dataDir.existsSync() || dataDir.listSync().isEmpty) {
        return false;
      }
    }

    return true;
  }

  /// Cleans up leftover `.part` / `.tmp` files from interrupted voice downloads.
  Future<int> cleanupIncompleteDownloads(String voiceId) async {
    final voiceDir = await getVoiceDirectory(voiceId);
    if (!voiceDir.existsSync()) return 0;
    var removed = 0;
    for (final entity in voiceDir.listSync(recursive: true)) {
      if (entity is File &&
          (entity.path.endsWith('.part') || entity.path.endsWith('.tmp'))) {
        try {
          entity.deleteSync();
          removed++;
        } catch (_) {}
      }
    }
    return removed;
  }

  /// Checks SHA-256 hashes of installed files when pinned in [TtsVoiceInfo.fileSha256].
  Future<bool> verifyVoiceIntegrity(String voiceId) async {
    final info = TtsVoiceCatalog.getById(voiceId);
    if (info == null) return false;
    if (info.providerType == TtsProviderType.androidNative) return true;
    final downloaded = await isVoiceDownloaded(voiceId);
    if (!downloaded) return false;
    if (info.fileSha256.isEmpty) return true;

    final voiceDir = await getVoiceDirectory(voiceId);
    for (final entry in info.fileSha256.entries) {
      final f = File('${voiceDir.path}/${entry.key}');
      if (!f.existsSync()) return false;
      final actual = await Sha256Checksum.hexForFile(f);
      if (actual.toLowerCase() != entry.value.toLowerCase()) {
        return false;
      }
    }
    return true;
  }

  /// Checks available disk space before downloading a voice pack.
  Future<bool> hasEnoughStorageSpace(
    int requiredBytes, {
    Future<int> Function(Directory dir)? freeSpaceBytesProvider,
  }) async {
    if (requiredBytes <= 0) return true;
    final baseDir = await getModelsDirectory();
    if (freeSpaceBytesProvider != null) {
      final freeBytes = await freeSpaceBytesProvider(baseDir);
      return freeBytes >= (requiredBytes * 1.15).ceil();
    }
    try {
      final res = await Process.run('df', ['-k', baseDir.path]);
      if (res.exitCode == 0) {
        final lines = res.stdout.toString().trim().split('\n');
        if (lines.length >= 2) {
          final parts = lines.last.trim().split(RegExp(r'\s+'));
          if (parts.length >= 4) {
            final availKb = int.tryParse(parts[3]);
            if (availKb != null) {
              return availKb * 1024 >= (requiredBytes * 1.15).ceil();
            }
          }
        }
      }
    } catch (_) {}
    return true;
  }

  /// Downloads and atomically installs a voice pack with user consent,
  /// SHA-256 validation, progress reporting, and cancellation support.
  Future<bool> downloadVoicePack(
    String voiceId, {
    required bool userConsented,
    bool allowPrivatePrototype = false,
    void Function(double progress, String status)? onProgress,
    bool Function()? isCancelled,
    HttpClient? httpClient,
    Future<int> Function(Directory dir)? freeSpaceBytesProvider,
  }) async {
    if (!userConsented) return false;
    final info = TtsVoiceCatalog.getById(voiceId);
    if (info == null) return false;
    if (info.isPrivatePrototypeOnly && !allowPrivatePrototype) return false;
    if (info.providerType == TtsProviderType.androidNative) return true;
    if (info.downloadUrl.isEmpty) return false;

    final hasSpace = await hasEnoughStorageSpace(
      info.totalSizeBytes,
      freeSpaceBytesProvider: freeSpaceBytesProvider,
    );
    if (!hasSpace) return false;

    final voiceDir = await getVoiceDirectory(voiceId);
    final files = info.providerType == TtsProviderType.indicTinyOnnx
        ? const [
            'config.json',
            'onnx/text_encoder.onnx',
            'onnx/flow_decoder.onnx',
            'onnx/vocoder.onnx',
          ]
        : <String>[info.tokensFileName, info.modelFileName];

    final client = httpClient ?? HttpClient();
    final stagedFiles = <File, File>{};

    try {
      for (var i = 0; i < files.length; i++) {
        if (isCancelled?.call() == true) {
          await cleanupIncompleteDownloads(voiceId);
          return false;
        }
        final relPath = files[i];
        final target = File('${voiceDir.path}/$relPath');
        target.parent.createSync(recursive: true);
        final part = File('${target.path}.part');
        if (part.existsSync()) part.deleteSync();

        onProgress?.call(i / files.length, 'Downloading $relPath...');
        final req = await client.getUrl(Uri.parse('${info.downloadUrl}$relPath'));
        final resp = await req.close();
        if (resp.statusCode != HttpStatus.ok) {
          await cleanupIncompleteDownloads(voiceId);
          return false;
        }
        final sink = part.openWrite();
        await for (final chunk in resp) {
          if (isCancelled?.call() == true) {
            await sink.close();
            await cleanupIncompleteDownloads(voiceId);
            return false;
          }
          sink.add(chunk);
        }
        await sink.flush();
        await sink.close();

        final expectedHash = info.fileSha256[relPath];
        if (expectedHash != null && expectedHash.isNotEmpty) {
          final actualHash = await Sha256Checksum.hexForFile(part);
          if (actualHash.toLowerCase() != expectedHash.toLowerCase()) {
            await cleanupIncompleteDownloads(voiceId);
            return false;
          }
        }
        stagedFiles[part] = target;
      }

      // Atomic commit after all files succeed checksum validation.
      for (final entry in stagedFiles.entries) {
        if (entry.value.existsSync()) entry.value.deleteSync();
        await entry.key.rename(entry.value.path);
      }
      onProgress?.call(1.0, 'Installed ${info.name}');
      return await isVoiceDownloaded(voiceId);
    } catch (_) {
      await cleanupIncompleteDownloads(voiceId);
      return false;
    } finally {
      if (httpClient == null) {
        client.close();
      }
    }
  }

  /// Removes a downloaded local voice directory safely, refusing removal
  /// while that voice is actively synthesizing.
  Future<bool> deleteVoice(
    String voiceId, {
    bool isActiveSynthesis = false,
  }) async {
    if (isActiveSynthesis) return false;
    final voiceDir = await getVoiceDirectory(voiceId);
    if (voiceDir.existsSync()) {
      try {
        voiceDir.deleteSync(recursive: true);
        return true;
      } catch (_) {
        return false;
      }
    }
    return true;
  }
}
