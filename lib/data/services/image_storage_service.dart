import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/kitchen_models.dart';

class _ImageProcessRequest {
  final Uint8List sourceBytes;
  final String fullPath;
  final String thumbPath;

  _ImageProcessRequest({
    required this.sourceBytes,
    required this.fullPath,
    required this.thumbPath,
  });
}

void _processAndWriteImage(_ImageProcessRequest req) {
  final decoded = img.decodeImage(req.sourceBytes);
  if (decoded == null) {
    File(req.fullPath).writeAsBytesSync(req.sourceBytes, flush: true);
    File(req.thumbPath).writeAsBytesSync(req.sourceBytes, flush: true);
    return;
  }

  final oriented = img.bakeOrientation(decoded);

  final fullImage = oriented.width > 960 || oriented.height > 960
      ? img.copyResize(
          oriented,
          width: oriented.width >= oriented.height ? 960 : null,
          height: oriented.height > oriented.width ? 960 : null,
          interpolation: img.Interpolation.linear,
        )
      : oriented;

  final thumbImage = oriented.width > 240 || oriented.height > 240
      ? img.copyResize(
          oriented,
          width: oriented.width >= oriented.height ? 240 : null,
          height: oriented.height > oriented.width ? 240 : null,
          interpolation: img.Interpolation.linear,
        )
      : oriented;

  final fullBytes = img.encodeJpg(fullImage, quality: 78);
  final thumbBytes = img.encodeJpg(thumbImage, quality: 70);

  File(req.fullPath).writeAsBytesSync(fullBytes, flush: true);
  File(req.thumbPath).writeAsBytesSync(thumbBytes, flush: true);
}

class ImageStorageService {
  final ImagePicker _picker = ImagePicker();
  final Uuid _uuid = const Uuid();

  Future<Directory> _imagesDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'product_images'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<PendingImagePaths?> pickAndCompress(ImageSource source) async {
    final XFile? picked = await _picker.pickImage(
      source: source,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 85,
    );
    if (picked == null) return null;

    final bytes = await picked.readAsBytes();
    final dir = await _imagesDir();
    final key = _uuid.v4();
    final fullPath = p.join(dir.path, '${key}_full.jpg');
    final thumbPath = p.join(dir.path, '${key}_thumb.jpg');

    await compute(
      _processAndWriteImage,
      _ImageProcessRequest(
        sourceBytes: bytes,
        fullPath: fullPath,
        thumbPath: thumbPath,
      ),
    );

    return PendingImagePaths(fullPath: fullPath, thumbPath: thumbPath);
  }

  Future<String> saveDownloadedImage(String productId, Uint8List bytes) async {
    final dir = await _imagesDir();
    final filePath = p.join(dir.path, 'remote_$productId.jpg');
    await File(filePath).writeAsBytes(bytes, flush: true);
    return filePath;
  }

  Future<void> deleteQuietly(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {
      // Safe best-effort cleanup.
    }
  }
}
