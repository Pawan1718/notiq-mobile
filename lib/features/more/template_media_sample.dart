import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import '../../core/api/api_response.dart';
import '../../core/api/api_client.dart';

const maxMobileTemplateSampleBytes = 20 * 1024 * 1024;

String? templateMediaMime(String filename, String format) {
  final extension = filename.split('.').last.toLowerCase();
  final mime = switch (extension) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'mp4' => 'video/mp4',
    'pdf' => 'application/pdf',
    _ => null,
  };
  final expected = switch (format) {
    'IMAGE' => mime?.startsWith('image/') == true,
    'VIDEO' => mime == 'video/mp4',
    'DOCUMENT' => mime == 'application/pdf',
    _ => false,
  };
  return expected ? mime : null;
}

class TemplateMediaSample {
  const TemplateMediaSample({required this.handle, required this.name,
    required this.mime, required this.size, required this.previewBytes});
  final String handle, name, mime;
  final int size;
  final Uint8List? previewBytes;
}

Future<TemplateMediaSample?> selectAndUploadTemplateSample(
    ApiClient api, int providerId, String format) async {
  final selection = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: switch (format) {
      'IMAGE' => ['jpg', 'jpeg', 'png'],
      'VIDEO' => ['mp4'],
      'DOCUMENT' => ['pdf'],
      _ => [],
    },
    withData: true,
    allowMultiple: false,
  );
  if (selection == null || selection.files.isEmpty) return null;
  final file = selection.files.single;
  final mime = templateMediaMime(file.name, format);
  if (mime == null || file.size <= 0 || file.size > maxMobileTemplateSampleBytes ||
      file.bytes == null || file.bytes!.length != file.size) {
    throw const ApiFailure('Choose a supported media file up to 20 MB.');
  }
  // Use the authenticated ApiClient interceptor. No access token is exposed
  // to widgets or uploaded to an untrusted external service.
  try {
    final form = FormData.fromMap({
      'providerSettingId': providerId,
      'file': MultipartFile.fromBytes(file.bytes!, filename: file.name,
        contentType: DioMediaType.parse(mime)),
    });
    final response = await api.dio.post<Object?>(
      '/api/communication/whatsapp/meta-templates/sample-media', data: form);
    if (response.data is! Map) {
      throw const ApiFailure('Unexpected sample upload response.');
    }
    final result = ApiResponse<Map<String,dynamic>>.fromJson(
      Map<String,dynamic>.from(response.data as Map),
      (v) => Map<String,dynamic>.from(v as Map),
    );
    if ((response.statusCode ?? 500) >= 400 || !result.success) {
      throw ApiFailure(result.message.isNotEmpty ? result.message : 'Upload failed.',
        statusCode: response.statusCode);
    }
    final data = result.data;
    if (data == null || data['headerHandle'] is! String ||
        (data['headerHandle'] as String).trim().isEmpty ||
        data['size'] != file.size) {
      throw const ApiFailure('Sample upload could not be confirmed.');
    }
    return TemplateMediaSample(
      handle: (data['headerHandle'] as String).trim(),
      name: file.name, mime: mime, size: file.size,
      previewBytes: format == 'IMAGE' ? file.bytes : null);
  } on DioException {
    throw const ApiFailure('Sample upload failed. Check the connection.');
  }
}
