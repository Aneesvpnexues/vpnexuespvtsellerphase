import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/app_storage.dart';
import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../widgets/design_canvas.dart';
import '../widgets/label_text.dart';

/// Signature for the report photo picker so tests can inject a fake.
typedef ReportPhotoPicker = Future<Uint8List?> Function();

/// "Report a problem" form (Zeplin "Android Compact - 200").
///
/// Built against a 412x917 artboard. The topic/contact chips are single
/// select, the order id and description are real text fields, "Add a photo"
/// opens the gallery (or an injected [ReportPhotoPicker]) and Submit validates
/// the form before confirming the request.
class ReportProblemScreen extends StatefulWidget {
  const ReportProblemScreen({super.key, this.photoPicker});

  /// Overrides the gallery picker, used by widget tests.
  final ReportPhotoPicker? photoPicker;

  static const double designWidth = 412;
  static const double designHeight = 917;
  static const double trimTop = 49;

  static const _titleStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 20,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.2,
    color: Colors.black,
  );
  static const _sectionStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.12,
    color: Colors.black,
  );
  static const _placeholderStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.12,
    color: Color(0x7D000000),
  );
  static const _inputStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.12,
    color: Colors.black,
  );
  static const _hintStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 10,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
    color: Color(0x7D000000),
  );
  static const _heroMutedStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.12,
    color: Color(0xFFB6C5BC),
  );
  static const _heroKickerStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.12,
    color: Color(0xFFB6C5BC),
  );
  static const _heroTitleStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 26,
    fontWeight: FontWeight.w900,
    letterSpacing: 0.26,
    color: Color(0xFFC6E96D),
  );
  static const _supportStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 8,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.08,
    color: Color(0xFFCDEB6B),
  );
  static const _submitStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 14,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.14,
    color: Color(0xFFC6E96D),
  );

  static const _cardBorder = Color(0x14000000);
  static const _chipBorder = Color(0x14000000);
  static const _darkGreen = Color(0xFF0D3B20);

  @override
  State<ReportProblemScreen> createState() => _ReportProblemScreenState();
}

class _ReportProblemScreenState extends State<ReportProblemScreen> {
  String? _topic;
  String? _contact;
  Uint8List? _photo;
  late final TextEditingController _orderId;
  late final TextEditingController _description;

  @override
  void initState() {
    super.initState();
    _orderId = TextEditingController();
    _description = TextEditingController();
    _orderId.addListener(_saveDraft);
    _description.addListener(_saveDraft);
    _restoreDraft();
  }

  @override
  void dispose() {
    _saveDraft();
    _orderId.removeListener(_saveDraft);
    _description.removeListener(_saveDraft);
    _orderId.dispose();
    _description.dispose();
    super.dispose();
  }

  void _restoreDraft() {
    final KeyValueStore? storage = AppStorage.current;
    if (storage == null) return;
    final String? raw = storage.readString(StorageKeys.reportProblemDraftKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final Map<String, dynamic> draft =
          jsonDecode(raw) as Map<String, dynamic>;
      final String? topic = draft['topic'] as String?;
      final String? contact = draft['contact'] as String?;
      final String orderId = draft['orderId'] as String? ?? '';
      final String description = draft['description'] as String? ?? '';
      final String? photoBase64 = draft['photoBase64'] as String?;
      Uint8List? photo;
      if (photoBase64 != null && photoBase64.isNotEmpty) {
        photo = base64Decode(photoBase64);
      }
      if (!mounted) return;
      setState(() {
        _topic = topic;
        _contact = contact;
        _photo = photo;
      });
      _orderId.value = TextEditingValue(
        text: orderId,
        selection: TextSelection.collapsed(offset: orderId.length),
      );
      _description.value = TextEditingValue(
        text: description,
        selection: TextSelection.collapsed(offset: description.length),
      );
    } catch (_) {
      // Corrupt draft — ignore and start fresh.
    }
  }

  void _saveDraft() {
    final KeyValueStore? storage = AppStorage.current;
    if (storage == null) return;
    final Map<String, Object?> draft = <String, Object?>{
      'topic': _topic,
      'contact': _contact,
      'orderId': _orderId.text,
      'description': _description.text,
      'photoBase64': _photo == null ? null : base64Encode(_photo!),
    };
    storage
        .writeString(StorageKeys.reportProblemDraftKey, jsonEncode(draft))
        .ignore();
  }

  void _clearDraft() {
    final KeyValueStore? storage = AppStorage.current;
    if (storage == null) return;
    storage.remove(StorageKeys.reportProblemDraftKey).ignore();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<Uint8List?> _pickFromGallery() async {
    final XFile? file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (file == null) return null;
    return file.readAsBytes();
  }

  Future<void> _pickPhoto() async {
    Uint8List? bytes;
    try {
      bytes = await (widget.photoPicker ?? _pickFromGallery)();
    } catch (_) {
      if (mounted) _showMessage(AppStrings.trOf(context, 'Could not open the photo picker.'));
      return;
    }
    if (!mounted || bytes == null) return;
    setState(() => _photo = bytes);
    _saveDraft();
  }

  Future<void> _submit() async {
    final String? topic = _topic;
    if (topic == null) {
      _showMessage(AppStrings.trOf(context, 'Choose what this is about.'));
      return;
    }
    if (_description.text.trim().isEmpty) {
      _showMessage(AppStrings.trOf(context, 'Tell us what happened.'));
      return;
    }
    final String? contact = _contact;
    if (contact == null) {
      _showMessage(AppStrings.trOf(context, 'Choose how we should reach you.'));
      return;
    }

    FocusScope.of(context).unfocus();
    final bool? done = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('report-success-dialog'),
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(20)),
        ),
        title: Text(AppStrings.trOf(context, 'Request submitted')),
        content: Text(
          AppStrings.trOf(context, 'Thanks! We will look into your issue and get back to you via {contact}.')
              .replaceAll('{contact}', contact),
        ),
        actions: [
          TextButton(
            key: const Key('report-dialog-done'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(AppStrings.trOf(context, 'Done')),
          ),
        ],
      ),
    );
    if (done == true) {
      _clearDraft();
      if (mounted) Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isTa = Localizations.localeOf(context).languageCode == 'ta';
    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: SafeArea(
        bottom: false,
        child: isTa ? _buildTa(context) : _buildDefault(context),
      ),
    );
  }

  Widget _buildDefault(BuildContext context) {
    return DesignCanvas(
      designWidth: ReportProblemScreen.designWidth,
      designHeight: ReportProblemScreen.designHeight,
      trimTop: ReportProblemScreen.trimTop,
      child: Stack(
        children: [
          Positioned(left: 22, top: 73, child: _BackCircle()),
          Positioned(
            left: 68,
            top: 73,
            child: LabelText(
              AppStrings.trOf(context, 'Report a problem'),
              ReportProblemScreen._titleStyle,
              width: 170,
            ),
          ),
          Positioned(left: 25, top: 121, child: _SupportHero()),
          Positioned(left: 22, top: 255, child: _FormCard()),
          Positioned(
            left: 45,
            top: 272,
            child: LabelText(
              AppStrings.trOf(context, 'What is this about?'),
              ReportProblemScreen._sectionStyle,
              width: 114,
            ),
          ),
          Positioned(
            left: 41,
            top: 302,
            right: 24,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final label in ['Order', 'Product', 'Payment', 'Account', 'Other'])
                  _topicChip(label),
              ],
            ),
          ),
          Positioned(
            left: 45,
            top: 384,
            child: LabelText(AppStrings.trOf(context, 'Order ID'), ReportProblemScreen._sectionStyle, width: 50),
          ),
          Positioned(
            left: 45,
            top: 410,
            child: Container(
              width: 319,
              height: 41,
              decoration: const BoxDecoration(color: AppColors.orderPale, borderRadius: BorderRadius.all(Radius.circular(10))),
            ),
          ),
          Positioned(left: 60, top: 424, child: _AlignBoxIcon()),
          Positioned(
            left: 86,
            top: 418,
            width: 258,
            height: 25,
            child: _orderIdField(),
          ),
          Positioned(
            left: 45,
            top: 462,
            child: LabelText(AppStrings.trOf(context, 'Tell us what happened'), ReportProblemScreen._sectionStyle, width: 133),
          ),
          Positioned(
            left: 45,
            top: 488,
            child: Container(
              width: 319,
              height: 101,
              decoration: const BoxDecoration(color: AppColors.orderPale, borderRadius: BorderRadius.all(Radius.circular(10))),
            ),
          ),
          Positioned(left: 60, top: 496, width: 289, height: 85, child: _descriptionField()),
          Positioned(
            left: 45,
            top: 600,
            child: LabelText(AppStrings.trOf(context, 'Add a photo'), ReportProblemScreen._sectionStyle, width: 72),
          ),
          Positioned(
            left: 45,
            top: 626,
            child: _PhotoTile(photo: _photo, onTap: _pickPhoto, onRemove: () { setState(() => _photo = null); _saveDraft(); }),
          ),
          Positioned(
            left: 110,
            top: 636,
            right: 24,
            child: Text(AppStrings.trOf(context, 'A screenshot or photo helps us fix it faster'), style: ReportProblemScreen._hintStyle, softWrap: true),
          ),
          Positioned(
            left: 45,
            top: 692,
            child: LabelText(AppStrings.trOf(context, 'How should we reach you?'), ReportProblemScreen._sectionStyle, width: 150),
          ),
          Positioned(
            left: 41,
            top: 722,
            right: 24,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final label in ['Call me', 'WhatsApp', 'Email'])
                  _contactChip(label),
              ],
            ),
          ),
          Positioned(
            left: 25,
            right: 25,
            top: 830,
            child: SafeArea(
              top: false,
              child: SizedBox(
                width: double.infinity,
                height: 53,
                child: _submitButton(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTa(BuildContext context) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _BackCircle(),
              const SizedBox(width: 20),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(AppStrings.trOf(context, 'Report a problem'), style: ReportProblemScreen._titleStyle),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _TaSupportHero(),
          const SizedBox(height: 20),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            decoration: BoxDecoration(
              color: const Color(0xFFFEFEFE),
              borderRadius: const BorderRadius.all(Radius.circular(20)),
              border: Border.all(color: ReportProblemScreen._cardBorder),
              boxShadow: const [
                BoxShadow(color: Color(0x1AB8B8B8), offset: Offset(0, 1), blurRadius: 3),
                BoxShadow(color: Color(0x17B8B8B8), offset: Offset(0, 6), blurRadius: 6),
                BoxShadow(color: Color(0x0DB8B8B8), offset: Offset(0, 13), blurRadius: 8),
                BoxShadow(color: Color(0x03B8B8B8), offset: Offset(0, 23), blurRadius: 9),
                BoxShadow(color: Color(0x00B8B8B8), offset: Offset(0, 36), blurRadius: 10),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppStrings.trOf(context, 'What is this about?'), style: ReportProblemScreen._sectionStyle),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8, runSpacing: 8,
                  children: [for (final label in ['Order', 'Product', 'Payment', 'Account', 'Other']) _topicChip(label)],
                ),
                const SizedBox(height: 16),
                Text(AppStrings.trOf(context, 'Order ID'), style: ReportProblemScreen._sectionStyle),
                const SizedBox(height: 8),
                Container(
                  height: 41,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: const BoxDecoration(color: AppColors.orderPale, borderRadius: BorderRadius.all(Radius.circular(10))),
                  child: Row(children: [const _AlignBoxIcon(), const SizedBox(width: 8), Expanded(child: _orderIdField())]),
                ),
                const SizedBox(height: 16),
                Text(AppStrings.trOf(context, 'Tell us what happened'), style: ReportProblemScreen._sectionStyle, softWrap: true),
                const SizedBox(height: 8),
                Container(
                  height: 101,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  decoration: const BoxDecoration(color: AppColors.orderPale, borderRadius: BorderRadius.all(Radius.circular(10))),
                  child: _descriptionField(),
                ),
                const SizedBox(height: 16),
                Text(AppStrings.trOf(context, 'Add a photo'), style: ReportProblemScreen._sectionStyle),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _PhotoTile(photo: _photo, onTap: _pickPhoto, onRemove: () { setState(() => _photo = null); _saveDraft(); }),
                    const SizedBox(width: 12),
                    Expanded(child: Padding(padding: const EdgeInsets.only(top: 8), child: Text(AppStrings.trOf(context, 'A screenshot or photo helps us fix it faster'), style: ReportProblemScreen._hintStyle, softWrap: true))),
                  ],
                ),
                const SizedBox(height: 16),
                Text(AppStrings.trOf(context, 'How should we reach you?'), style: ReportProblemScreen._sectionStyle, softWrap: true),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8, runSpacing: 8,
                  children: [for (final label in ['Call me', 'WhatsApp', 'Email']) _contactChip(label)],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SafeArea(
            top: false,
            child: SizedBox(width: double.infinity, height: 53, child: _submitButton()),
          ),
        ],
      ),
    );
  }

  Widget _topicChip(String label) {
    return ChoiceChip(
      key: Key('report-topic-${label.toLowerCase()}'),
      label: Text(AppStrings.trOf(context, label)),
      selected: _topic == label,
      onSelected: (_) { setState(() => _topic = label); _saveDraft(); },
      selectedColor: ReportProblemScreen._darkGreen,
      backgroundColor: Colors.white,
      labelStyle: TextStyle(fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w600, color: _topic == label ? const Color(0xFFC6E96D) : const Color(0xFF6B7B6F)),
      side: BorderSide(color: _topic == label ? ReportProblemScreen._darkGreen : ReportProblemScreen._chipBorder),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _contactChip(String label) {
    return ChoiceChip(
      key: Key(label == 'Call me' ? 'report-contact-call' : 'report-contact-${label.toLowerCase()}'),
      label: Text(AppStrings.trOf(context, label)),
      selected: _contact == label,
      onSelected: (_) { setState(() => _contact = label); _saveDraft(); },
      selectedColor: ReportProblemScreen._darkGreen,
      backgroundColor: Colors.white,
      labelStyle: TextStyle(fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w600, color: _contact == label ? const Color(0xFFC6E96D) : const Color(0xFF6B7B6F)),
      side: BorderSide(color: _contact == label ? ReportProblemScreen._darkGreen : ReportProblemScreen._chipBorder),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _orderIdField() {
    return TextField(
      key: const Key('report-order-id-field'),
      controller: _orderId,
      style: ReportProblemScreen._inputStyle.copyWith(height: 25 / 12, leadingDistribution: TextLeadingDistribution.even),
      cursorColor: ReportProblemScreen._darkGreen,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration.collapsed(
        hintText: AppStrings.trOf(context, 'e.g. #NX4582'),
        hintStyle: ReportProblemScreen._placeholderStyle.copyWith(height: 25 / 12, leadingDistribution: TextLeadingDistribution.even),
      ),
    );
  }

  Widget _descriptionField() {
    return TextField(
      key: const Key('report-description-field'),
      controller: _description,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      style: ReportProblemScreen._inputStyle.copyWith(height: 25 / 12, leadingDistribution: TextLeadingDistribution.even),
      cursorColor: ReportProblemScreen._darkGreen,
      decoration: InputDecoration.collapsed(
        hintText: AppStrings.trOf(context, 'Describe the problem in a few words'),
        hintStyle: ReportProblemScreen._placeholderStyle.copyWith(height: 25 / 12, leadingDistribution: TextLeadingDistribution.even),
      ),
    );
  }

  Widget _submitButton() {
    return FilledButton(
      key: const Key('report-submit'),
      onPressed: _submit,
      style: FilledButton.styleFrom(
        backgroundColor: ReportProblemScreen._darkGreen,
        foregroundColor: const Color(0xFFC6E96D),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(26))),
        textStyle: ReportProblemScreen._submitStyle,
      ),
      child: Text(AppStrings.trOf(context, 'Submit')),
    );
  }
}

class _BackCircle extends StatelessWidget {
  const _BackCircle();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const Key('report-back'),
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).maybePop(),
      child: Container(
        width: 25,
        height: 25,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(color: Color(0x1A000000), blurRadius: 1),
            BoxShadow(
              color: Color(0x17000000),
              offset: Offset(0, 1),
              blurRadius: 1,
            ),
            BoxShadow(
              color: Color(0x0D000000),
              offset: Offset(1, 2),
              blurRadius: 1,
            ),
            BoxShadow(
              color: Color(0x03000000),
              offset: Offset(1, 3),
              blurRadius: 1,
            ),
            BoxShadow(
              color: Color(0x00000000),
              offset: Offset(2, 5),
              blurRadius: 2,
            ),
          ],
        ),
        child: Center(
          child: Image.asset('assets/order/ic_back.png', width: 15, height: 15),
        ),
      ),
    );
  }
}

class _TaSupportHero extends StatelessWidget {
  const _TaSupportHero();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(24)),
        gradient: LinearGradient(
          begin: Alignment(-0.704419945067802, -0.5811517293366738),
          end: Alignment(0.4779005750097418, 0.380281631141034),
          colors: [Color(0xFF0B341B), Color(0xFF135029)],
        ),
        boxShadow: [
          BoxShadow(color: Color(0x1A000000), offset: Offset(0, 7), blurRadius: 15),
          BoxShadow(color: Color(0x17000000), offset: Offset(0, 27), blurRadius: 27),
          BoxShadow(color: Color(0x0D000000), offset: Offset(0, 60), blurRadius: 36),
          BoxShadow(color: Color(0x03000000), offset: Offset(0, 107), blurRadius: 43),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0.823, -0.322),
                    radius: 1.1,
                    colors: [Color(0xD13CA35A), Color(0xA33CA35A), Color(0x6B3CA35A), Color(0x1A3CA35A), Color(0x003CA35A)],
                    stops: [0, 0.19, 0.42, 0.56, 1],
                  ),
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(AppStrings.trOf(context, 'New request'), style: ReportProblemScreen._heroKickerStyle)),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.all(Radius.circular(14)),
                        border: Border.all(color: const Color(0x63CDEB6B), width: 1),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const _LimeDot(),
                          const SizedBox(width: 5),
                          Text(AppStrings.trOf(context, 'Support'), style: ReportProblemScreen._supportStyle),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(AppStrings.trOf(context, 'Tell us the issue'), style: ReportProblemScreen._heroTitleStyle, softWrap: true),
                const SizedBox(height: 8),
                Text(AppStrings.trOf(context, "We\u2019ll look into it and get back to you"), style: ReportProblemScreen._heroMutedStyle, softWrap: true),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SupportHero extends StatelessWidget {
  const _SupportHero();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 362,
      height: 118,
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(24)),
        gradient: LinearGradient(
          begin: Alignment(-0.704419945067802, -0.5811517293366738),
          end: Alignment(0.4779005750097418, 0.380281631141034),
          colors: [Color(0xFF0B341B), Color(0xFF135029)],
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x1A000000),
            offset: Offset(0, 7),
            blurRadius: 15,
          ),
          BoxShadow(
            color: Color(0x17000000),
            offset: Offset(0, 27),
            blurRadius: 27,
          ),
          BoxShadow(
            color: Color(0x0D000000),
            offset: Offset(0, 60),
            blurRadius: 36,
          ),
          BoxShadow(
            color: Color(0x03000000),
            offset: Offset(0, 107),
            blurRadius: 43,
          ),
          BoxShadow(
            color: Color(0x00000000),
            offset: Offset(0, 167),
            blurRadius: 47,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0.823, -0.322),
                    radius: 1.1,
                    colors: [
                      Color(0xD13CA35A),
                      Color(0xA33CA35A),
                      Color(0x6B3CA35A),
                      Color(0x1A3CA35A),
                      Color(0x003CA35A),
                    ],
                    stops: [0, 0.19, 0.42, 0.56, 1],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 20,
              top: 18,
              child: LabelText(
                AppStrings.trOf(context, 'New request'),
                ReportProblemScreen._heroKickerStyle,
                width: 75,
                height: 13,
              ),
            ),
            Positioned(
              right: 20,
              top: 14,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.all(Radius.circular(14)),
                  border: Border.all(color: const Color(0x63CDEB6B), width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _LimeDot(),
                    const SizedBox(width: 5),
                    Text(
                      AppStrings.trOf(context, 'Support'),
                      style: ReportProblemScreen._supportStyle,
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 20,
              top: 52,
              child: LabelText(
                AppStrings.trOf(context, 'Tell us the issue'),
                ReportProblemScreen._heroTitleStyle,
                width: 214,
              ),
            ),
            Positioned(
              left: 20,
              top: 79,
              child: LabelText(
                AppStrings.trOf(context, 'We\u2019ll look into it and get back to you'),
                ReportProblemScreen._heroMutedStyle,
                width: 211,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LimeDot extends StatelessWidget {
  const _LimeDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 6,
      height: 6,
      decoration: const BoxDecoration(
        color: Color(0xFFCDEB6B),
        shape: BoxShape.circle,
      ),
    );
  }
}

class _FormCard extends StatelessWidget {
  const _FormCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 368,
      height: 521,
      decoration: BoxDecoration(
        color: const Color(0xFFFEFEFE),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        border: Border.all(color: ReportProblemScreen._cardBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1AB8B8B8),
            offset: Offset(0, 1),
            blurRadius: 3,
          ),
          BoxShadow(
            color: Color(0x17B8B8B8),
            offset: Offset(0, 6),
            blurRadius: 6,
          ),
          BoxShadow(
            color: Color(0x0DB8B8B8),
            offset: Offset(0, 13),
            blurRadius: 8,
          ),
          BoxShadow(
            color: Color(0x03B8B8B8),
            offset: Offset(0, 23),
            blurRadius: 9,
          ),
          BoxShadow(
            color: Color(0x00B8B8B8),
            offset: Offset(0, 36),
            blurRadius: 10,
          ),
        ],
      ),
    );
  }
}

class _AlignBoxIcon extends StatelessWidget {
  const _AlignBoxIcon();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(15, 15),
      painter: const _AlignBoxPainter(),
    );
  }
}

class _AlignBoxPainter extends CustomPainter {
  const _AlignBoxPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = const Color(0x8A000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(1.875, 1.25, 11.25, 12.5),
        const Radius.circular(2.2),
      ),
      stroke,
    );
    canvas.drawLine(const Offset(5, 7.5), const Offset(10, 7.5), stroke);
  }

  @override
  bool shouldRepaint(_AlignBoxPainter oldDelegate) => false;
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.photo,
    required this.onTap,
    required this.onRemove,
  });

  final Uint8List? photo;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const Key('report-photo-tile'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 53,
        height: 55,
        child: photo == null
            ? CustomPaint(
                painter: const _DashedTilePainter(),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(left: 19, top: 19, child: _CameraGlyph()),
                  ],
                ),
              )
            : Stack(
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: const BorderRadius.all(Radius.circular(15)),
                      child: Image.memory(photo!, fit: BoxFit.cover),
                    ),
                  ),
                  Positioned(
                    right: 1,
                    top: 1,
                    child: GestureDetector(
                      key: const Key('report-photo-remove'),
                      onTap: onRemove,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: const BoxDecoration(
                          color: ReportProblemScreen._darkGreen,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.close,
                          size: 12,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _DashedTilePainter extends CustomPainter {
  const _DashedTilePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0x66000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0.5, 0.5, size.width - 1, size.height - 1),
          const Radius.circular(15),
        ),
      );
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(metric.extractPath(distance, distance + 5), paint);
        distance += 10;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedTilePainter oldDelegate) => false;
}

class _CameraGlyph extends StatelessWidget {
  const _CameraGlyph();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 17,
      height: 17,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 1.594,
            top: 2.125,
            width: 13.813,
            height: 12.219,
            child: FittedBox(
              child: Icon(
                Icons.camera_alt,
                color: ReportProblemScreen._darkGreen,
              ),
            ),
          ),
          Positioned(
            left: 10.625,
            top: 9.917,
            child: Container(
              width: 6.375,
              height: 6.375,
              decoration: BoxDecoration(
                color: ReportProblemScreen._darkGreen,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1),
              ),
            ),
          ),
          Positioned(
            left: 12.042,
            top: 11.333,
            child: SizedBox(
              width: 3.542,
              height: 3.542,
              child: Stack(
                children: [
                  Positioned(
                    left: 1.271,
                    top: 0.738,
                    width: 1,
                    height: 2.066,
                    child: ColoredBox(color: Colors.white),
                  ),
                  Positioned(
                    left: 0.738,
                    top: 1.271,
                    width: 2.066,
                    height: 1,
                    child: ColoredBox(color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

