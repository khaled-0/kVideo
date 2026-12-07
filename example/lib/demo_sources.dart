import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:kvideo/kvideo.dart';

const String mp4Sample =
    'https://storage.googleapis.com/gvabox/media/samples/stock.mp4';

// Shaka's Angel One: adaptive HLS with multiple audio languages and subtitles.
const String hlsSample =
    'https://storage.googleapis.com/shaka-demo-assets/angel-one-hls/hls.m3u8';
const String dashSample =
    'https://storage.googleapis.com/shaka-demo-assets/angel-one/dash.mpd';

// Unified Streaming: a sliding live window and a separate, finite AES-128 VOD.
const String liveSample =
    'https://demo.unified-streaming.com/k8s/live/stable/live.isml/.m3u8';
const String aesHlsSample =
    'https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/'
    'tears-of-steel-aes.ism/.m3u8';

// Public DRM setups from the Shaka Player demo catalog:
// https://github.com/shaka-project/shaka-player/blob/main/demo/common/assets.js
const String widevineSample =
    'https://storage.googleapis.com/shaka-demo-assets/angel-one-widevine/dash.mpd';
const String widevineLicense = 'https://cwip-shaka-proxy.appspot.com/no_auth';

// EZDRM's published demo tuple. Its certificate is past its X.509 notAfter
// date; replace the tuple with a current test asset if FairPlay fails.
const String fairPlaySample = 'https://na-fps.ezdrm.com/demo/ezdrm/master.m3u8';
const String fairPlayLicense =
    'https://fps.ezdrm.com/api/licenses/b99ed9e5-c641-49d1-bfa8-43692b686ddb';
const String fairPlayCertificate =
    'https://fps.ezdrm.com/demo/video/eleisure.cer';

// Google's IMA sample tags: Single Skippable Inline.
// https://developers.google.com/interactive-media-ads/docs/sdks/android/client-side/tags
const String imaTagSample =
    'https://pubads.g.doubleclick.net/gampad/ads'
    '?iu=/21775744923/external/single_preroll_skippable&sz=640x480'
    '&ciu_szs=300x250%2C728x90&gdfp_req=1&output=vast'
    '&unviewed_position_start=1&env=vp&correlator=';

const _demoHeader = 'X-Demo-Header';

bool _isHttpsUrl(String value) {
  if (RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(value)) return false;
  final uri = Uri.tryParse(value);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      !uri.authority.contains('@') &&
      (!uri.hasPort || (uri.port > 0 && uri.port <= 65535));
}

String? _validateUrl(String? input, {bool required = false}) {
  final value = input?.trim() ?? '';
  if (value.isEmpty) return required ? 'Enter a URL.' : null;
  return _isHttpsUrl(value) ? null : 'Enter an HTTPS URL without credentials.';
}

String? _validateCertificate(String? value) {
  if (value == null || value.trim().isEmpty) return 'Enter a certificate.';
  if (_isHttpsUrl(value.trim())) return null;
  final compact = value.replaceAll(RegExp(r'\s'), '');
  if (RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(compact) &&
      compact.length % 4 == 0) {
    try {
      if (base64Decode(compact).isNotEmpty) return null;
    } on FormatException {
      // Keep the error on the field without echoing the input.
    }
  }
  return 'Enter an HTTPS URL or a base64-encoded certificate.';
}

/// Returns an edited copy, or null if the dialog is dismissed.
Future<Media?> editMedia(
  BuildContext context,
  Media initial, {
  bool license = false,
  bool certificate = false,
  bool adTag = false,
  String urlLabel = 'Media URL',
  bool showStart = true,
}) {
  final formKey = GlobalKey<FormState>();
  var url = initial.url;
  var licenseUrl = initial.drmLicenseUrl;
  var cert = initial.drmCertificate;
  var tag = initial.imaTagUrl;
  var start = initial.startFromSecond;
  final headers = {...?initial.headers};
  String? demoHeader;
  headers.removeWhere((name, value) {
    if (name.toLowerCase() != _demoHeader.toLowerCase()) return false;
    demoHeader = value;
    return true;
  });

  Widget field(
    String label,
    String? initialValue,
    ValueChanged<String?> save, {
    FormFieldValidator<String>? validator,
    TextInputType keyboard = TextInputType.url,
    String? hint,
    int maxLines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      initialValue: initialValue,
      decoration: InputDecoration(labelText: label, hintText: hint),
      keyboardType: keyboard,
      autocorrect: false,
      enableSuggestions: false,
      maxLines: maxLines,
      validator: validator,
      onSaved: (input) {
        final value = input?.trim();
        save(value == null || value.isEmpty ? null : value);
      },
    ),
  );

  return showDialog<Media>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Edit test source'),
      scrollable: true,
      content: Form(
        key: formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            field(
              urlLabel,
              url,
              (value) => url = value!,
              validator: (value) => _validateUrl(value, required: true),
            ),
            if (license)
              field(
                'DRM license URL',
                licenseUrl,
                (value) => licenseUrl = value,
                validator: (value) => _validateUrl(value, required: true),
              ),
            if (certificate)
              field(
                'FairPlay certificate',
                cert,
                (value) => cert = switch (value) {
                  null => null,
                  final value when _isHttpsUrl(value) => value,
                  final value => value.replaceAll(RegExp(r'\s'), ''),
                },
                validator: _validateCertificate,
                hint: 'HTTPS URL or base64',
                keyboard: TextInputType.multiline,
                maxLines: 2,
              ),
            if (adTag)
              field(
                'IMA ad tag URL',
                tag,
                (value) => tag = value,
                validator: _validateUrl,
              ),
            if (showStart)
              field(
                'Start at (seconds)',
                start?.toString(),
                (value) =>
                    start = value == null ? null : int.parse(value, radix: 10),
                keyboard: TextInputType.number,
                validator: (input) {
                  final value = input?.trim() ?? '';
                  if (value.isEmpty) return null;
                  final seconds = int.tryParse(value, radix: 10);
                  return seconds == null || seconds < 0
                      ? 'Enter a non-negative whole number.'
                      : null;
                },
              ),
            field(
              '$_demoHeader (optional)',
              demoHeader,
              (value) => demoHeader = value,
              keyboard: TextInputType.text,
              hint: 'Non-sensitive test value only',
              validator: (value) =>
                  RegExp(r'[^\x20-\x7e]').hasMatch(value ?? '')
                  ? 'Use printable ASCII only.'
                  : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final form = formKey.currentState!;
            if (!form.validate()) return;
            form.save();
            if (demoHeader case final value?) headers[_demoHeader] = value;
            Navigator.pop(
              dialogContext,
              Media(
                url: url,
                drmLicenseUrl: licenseUrl,
                drmCertificate: cert,
                startFromSecond: start,
                headers: headers.isEmpty ? null : headers,
                imaTagUrl: tag,
              ),
            );
          },
          child: const Text('Apply'),
        ),
      ],
    ),
  );
}
