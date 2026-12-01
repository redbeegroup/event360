import 'dart:typed_data';

import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../app/community_providers.dart';
import '../app/community_text.dart';
import '../app/format.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import '../widgets/post_sheet.dart' show RuneLimit;
import '../widgets/private_photo.dart';

/// A photo the person chose, in memory only until it is uploaded.
class PickedPhoto {
  const PickedPhoto(this.bytes);
  final Uint8List bytes;
}

/// Opens the gallery. Null when the person cancels. Tests override it.
final profilePhotoPickerProvider = Provider<Future<PickedPhoto?> Function()>((ref) => () async {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1024, maxHeight: 1024, imageQuality: 85);
      return f == null ? null : PickedPhoto(await f.readAsBytes());
    });

const maxProfilePhotoBytes = 5 * 1024 * 1024;

/// The file name (with the right extension, which sets the upload's content type) for JPEG, PNG or WebP bytes; null for anything else.
String? profilePhotoFileName(List<int> b) {
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'profile.jpg';
  if (b.length >= 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'profile.png';
  if (b.length >= 12 && String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') return 'profile.webp';
  return null;
}

/// A contact value as it is checked and saved: a phone in Myanmar digits in Latin digits (the server takes only those), and a web address
/// typed without a scheme ("linkedin.com/in/x") with `https://` in front. Anything with another scheme is left alone (and refused).
String _cleanContact(String kind, String raw) {
  final v = raw.trim();
  if (v.isEmpty) return v;
  if (kind == 'PHONE') return latinDigits(v);
  if (kind == 'LINK' && !RegExp(r'^[A-Za-z][A-Za-z0-9+.\-]*:').hasMatch(v)) return 'https://$v';
  return v;
}

class _ContactForm {
  _ContactForm(ProfileContact? c)
      : kind = c?.kind ?? 'EMAIL',
        show = c?.show ?? false,
        value = TextEditingController(text: c?.value ?? ''),
        label = TextEditingController(text: c?.label ?? '');
  String kind;
  bool show;
  final TextEditingController value;
  final TextEditingController label;
  String? error;
  void dispose() {
    value.dispose();
    label.dispose();
  }
}

/// My profile: the account's name and what other attendees may see (each detail has its own tick, unticked by default).
class MyProfileScreen extends ConsumerStatefulWidget {
  const MyProfileScreen({super.key});

  @override
  ConsumerState<MyProfileScreen> createState() => _MyProfileScreenState();
}

class _MyProfileScreenState extends ConsumerState<MyProfileScreen> {
  final _name = TextEditingController();
  final _company = TextEditingController();
  final _jobTitle = TextEditingController();
  final _headline = TextEditingController();
  final _contacts = <_ContactForm>[];
  bool _showCompany = false, _showJobTitle = false, _showHeadline = false, _showPhoto = false;
  String? _photoUrl;
  String? _filledFor;
  bool _filled = false;
  bool _saving = false;
  bool _photoBusy = false;
  String? _nameError;
  String? _photoError;
  String? _saveError;

  @override
  void dispose() {
    for (final c in [_name, _company, _jobTitle, _headline]) {
      c.dispose();
    }
    for (final c in _contacts) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(MyProfile p) {
    _name.text = p.displayName ?? '';
    _company.text = p.company ?? '';
    _jobTitle.text = p.jobTitle ?? '';
    _headline.text = p.headline ?? '';
    for (final c in _contacts) {
      c.dispose();
    }
    _contacts
      ..clear()
      ..addAll(p.contacts.map(_ContactForm.new));
    _showCompany = p.showCompany;
    _showJobTitle = p.showJobTitle;
    _showHeadline = p.showHeadline;
    _showPhoto = p.showPhoto;
    _photoUrl = p.photoUrl;
    _filled = true;
  }

  Future<void> _pickPhoto() async {
    final t = L10n.of(context);
    final picked = await ref.read(profilePhotoPickerProvider)();
    if (picked == null || !mounted) return;
    final bytes = picked.bytes;
    if (bytes.length > maxProfilePhotoBytes) {
      setState(() => _photoError = t.profilePhotoTooBig);
      return;
    }
    final name = profilePhotoFileName(bytes);
    if (name == null) {
      setState(() => _photoError = t.profilePhotoBadType);
      return;
    }
    setState(() {
      _photoBusy = true;
      _photoError = null;
    });
    try {
      final p = await ref.read(apiProvider).uploadProfilePhoto(bytes, name); // the bytes are not kept after this
      if (mounted) setState(() => _photoUrl = p.photoUrl);
    } on ApiException catch (e) {
      if (mounted) setState(() => _photoError = e.status == 413 ? t.profilePhotoTooBig : (e.status == 400 ? t.profilePhotoBadType : t.profilePhotoFailed));
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _removePhoto() async {
    final t = L10n.of(context);
    setState(() {
      _photoBusy = true;
      _photoError = null;
    });
    try {
      await ref.read(apiProvider).deleteProfilePhoto();
      if (mounted) {
        setState(() {
          _photoUrl = null;
          _showPhoto = false;
        });
      }
    } on ApiException {
      if (mounted) setState(() => _photoError = t.profilePhotoFailed);
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  String? _checkName(L10n t) {
    final n = _name.text.trim();
    if (n.isEmpty) return t.profileNameRequired;
    if (isPhoneLike(n)) return t.profileNamePhone;
    if (n.runes.length > 60) return t.profileNameLong;
    return null;
  }

  Future<void> _save() async {
    final t = L10n.of(context);
    final nameError = _checkName(t);
    var contactsOk = true;
    for (final c in _contacts) {
      final v = _cleanContact(c.kind, c.value.text);
      if (v != c.value.text.trim()) c.value.text = v; // shown as it will be saved (Latin digits, https://)
      c.error = contactUri(ProfileContact(kind: c.kind, value: v)) == null ? (c.kind == 'LINK' ? t.contactLinkBad : t.contactBad) : null;
      if (c.error != null) contactsOk = false;
    }
    setState(() {
      _nameError = nameError;
      _saveError = null;
    });
    if (nameError != null || !contactsOk) return;
    String? blankToNull(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).saveProfile({
        'displayName': _name.text.trim(),
        'company': blankToNull(_company),
        'jobTitle': blankToNull(_jobTitle),
        'headline': blankToNull(_headline),
        'contacts': [
          for (final c in _contacts) ProfileContact(kind: c.kind, value: _cleanContact(c.kind, c.value.text), label: blankToNull(c.label), show: c.show).toJson(),
        ],
        'showCompany': _showCompany,
        'showJobTitle': _showJobTitle,
        'showHeadline': _showHeadline,
        'showPhoto': _showPhoto && _photoUrl != null,
      });
      refreshCommunity(ref);
      ref.invalidate(myProfileProvider);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.profileSaved)));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.status == 400) {
          // The server is the authority; its words are English, so known refusals are shown in ours and the rest as a general message.
          final r = saveRefusal(t, e);
          _nameError = r.nameFieldError;
          _saveError = r.nameFieldError == null ? r.general : null;
        } else {
          _saveError = t.profileSaveFailed;
        }
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final t = L10n.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('profileDeleteDialog'),
        title: Text(t.profileDeleteAsk),
        content: Text(t.profileDeleteBody),
        actions: [
          TextButton(key: const Key('profileDeleteNo'), onPressed: () => Navigator.of(ctx).pop(false), child: Text(t.cancel)),
          TextButton(
            key: const Key('profileDeleteYes'),
            style: TextButton.styleFrom(foregroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(t.profileDeleteYes),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final keptName = ownedValue(ref.read(myProfileProvider).value, ref.read(communityUserProvider))?.displayName; // the saved name, not what was typed since
    try {
      await ref.read(apiProvider).deleteProfile();
      refreshCommunity(ref); // the guide, lists and listings stop saying "listed"
      ref.invalidate(myProfileProvider);
      if (mounted) {
        setState(() => _fill(MyProfile(displayName: keptName))); // an empty form; the name stays on the account
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.profileDeleted)));
      }
    } on ApiException {
      if (mounted) setState(() => _saveError = t.profileSaveFailed);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Events being hidden from right now (the button is busy, and a second tap does nothing) and those already hidden (gone from the list at once).
  final _hiding = <String>{};
  final _hidden = <String>{};

  Future<void> _hide(String eventId) async {
    if (!_hiding.add(eventId)) return;
    setState(() {});
    try {
      await setListedAndRefresh(ref, eventId, false);
      if (mounted) setState(() => _hidden.add(eventId));
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(actionFailedText(L10n.of(context), e))));
    } finally {
      _hiding.remove(eventId);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final lang = ref.watch(langProvider);
    final profile = ref.watch(myProfileProvider);
    Widget scaffold(Widget body) => Scaffold(appBar: AppBar(title: Text(t.myProfile)), body: body);

    final p = ref.owned(profile);
    if (p == null) {
      return scaffold(profile.hasError
          ? MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(myProfileProvider))
          : const Center(child: CircularProgressIndicator()));
    }
    if (!_filled || _filledFor != ownerOf(p)) {
      _filledFor = ownerOf(p);
      _fill(p);
    }

    Widget tick(Key key, bool value, ValueChanged<bool> onChanged) => CheckboxListTile(
          key: key,
          value: value,
          onChanged: (v) => setState(() => onChanged(v ?? false)),
          title: Text(t.profileShowThis, style: theme.textTheme.bodyMedium),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
        );

    Widget field(Key key, TextEditingController c, String label, {int? maxLength, String? error, TextInputType? type, String? help}) => TextField(
          key: key,
          controller: c,
          maxLength: maxLength,
          keyboardType: type,
          decoration: InputDecoration(labelText: label, errorText: error, helperText: help, helperMaxLines: 3, counterText: ''),
        );

    Widget contactCard(int i, _ContactForm c) {
      final valueLabel = switch (c.kind) { 'EMAIL' => t.contactValueEmail, 'PHONE' => t.contactValuePhone, _ => t.contactValueLink };
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.colorScheme.outlineVariant)),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DropdownButtonFormField<String>(
                key: Key('contactKind-$i'),
                initialValue: c.kind,
                isExpanded: true,
                items: [
                  DropdownMenuItem(value: 'EMAIL', child: Text(t.contactEmail)),
                  DropdownMenuItem(value: 'PHONE', child: Text(t.contactPhone)),
                  DropdownMenuItem(value: 'LINK', child: Text(t.contactLink)),
                ],
                onChanged: (v) => setState(() {
                  c.kind = v ?? c.kind;
                  c.error = null;
                }),
              ),
              const SizedBox(height: 10),
              field(Key('contactValue-$i'), c.value, valueLabel, error: c.error, type: c.kind == 'EMAIL' ? TextInputType.emailAddress : (c.kind == 'PHONE' ? TextInputType.phone : TextInputType.url)),
              const SizedBox(height: 10),
              field(Key('contactLabel-$i'), c.label, t.contactLabel, maxLength: 40),
              tick(Key('contactShow-$i'), c.show, (v) => c.show = v),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: Key('contactRemove-$i'),
                  onPressed: () => setState(() => _contacts.removeAt(i).dispose()),
                  icon: const Icon(Icons.delete_outline),
                  label: Text(t.contactRemove),
                ),
              ),
            ]),
          ),
        ),
      );
    }

    final listingsAsync = ref.watch(myListingsProvider);
    final listingsValue = ref.owned(listingsAsync);
    final listings = [for (final l in listingsValue ?? const <MyListing>[]) if (!_hidden.contains(l.eventId)) l];
    final listingsFailed = listingsAsync.hasError && listingsValue == null;

    return scaffold(ListView(
      key: const Key('myProfileList'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Text(t.profileIntro, key: const Key('profileIntro'), style: theme.textTheme.bodyMedium),
        const SizedBox(height: 6),
        Text(t.profileShownEverywhere, key: const Key('profileShownEverywhere'), style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        field(const Key('profileNameField'), _name, t.profileName, maxLength: 60, error: _nameError, help: t.profileNameHelp),
        const SizedBox(height: 12),
        Text(t.profilePhoto, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Row(children: [
          PrivatePhoto(_photoUrl, name: _name.text, size: 72),
          const SizedBox(width: 16),
          Expanded(
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              OutlinedButton(
                key: const Key('profilePhotoChoose'),
                style: E360Buttons.outline,
                onPressed: _photoBusy ? null : _pickPhoto,
                child: Text(_photoUrl == null ? t.profilePhotoChoose : t.profilePhotoChange),
              ),
              if (_photoUrl != null) TextButton(key: const Key('profilePhotoRemove'), onPressed: _photoBusy ? null : _removePhoto, child: Text(t.profilePhotoRemove)),
            ]),
          ),
        ]),
        if (_photoError != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_photoError!, key: const Key('profilePhotoError'), style: TextStyle(color: theme.colorScheme.error))),
        if (_photoUrl != null) tick(const Key('showPhoto'), _showPhoto, (v) => _showPhoto = v),
        if (_photoUrl != null && _showPhoto) Padding(padding: const EdgeInsets.only(left: 4, bottom: 4), child: Text(t.profilePhotoVisibleNow, key: const Key('profilePhotoVisibleNow'), style: theme.textTheme.bodySmall)),
        const SizedBox(height: 12),
        field(const Key('profileCompanyField'), _company, t.profileCompany, maxLength: 80),
        tick(const Key('showCompany'), _showCompany, (v) => _showCompany = v),
        const SizedBox(height: 4),
        field(const Key('profileJobTitleField'), _jobTitle, t.profileJobTitle, maxLength: 80),
        tick(const Key('showJobTitle'), _showJobTitle, (v) => _showJobTitle = v),
        const SizedBox(height: 4),
        TextField(
          key: const Key('profileHeadlineField'),
          controller: _headline,
          minLines: 2,
          maxLines: 4,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: const [RuneLimit(160)], // the server counts code points
          decoration: InputDecoration(
            labelText: t.profileHeadline,
            alignLabelWithHint: true,
            // The counter sits in the field (no row of its own) so the form does not grow by more than the second line.
            suffix: Text(t.postCounter(formatCount(_headline.text.runes.length, lang), formatCount(160, lang)), key: const Key('profileHeadlineCounter'), style: theme.textTheme.bodySmall),
          ),
          onChanged: (_) => setState(() {}),
        ),
        tick(const Key('showHeadline'), _showHeadline, (v) => _showHeadline = v),
        const SizedBox(height: 12),
        Text(t.profileContacts, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(t.profileContactsHint, style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        for (final (i, c) in _contacts.indexed) contactCard(i, c),
        if (_contacts.length < 3)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const Key('contactAdd'),
              style: E360Buttons.outline,
              onPressed: () => setState(() => _contacts.add(_ContactForm(null))),
              icon: const Icon(Icons.add),
              label: Text(t.contactAdd),
            ),
          ),
        if (_saveError != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_saveError!, key: const Key('profileSaveError'), style: TextStyle(color: theme.colorScheme.error))),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('profileSave'),
          style: E360Buttons.gold.copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(54))),
          onPressed: _saving ? null : _save,
          child: _saving ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: E360Colors.goldInk)) : Text(t.profileSave),
        ),
        if (listingsFailed) ...[
          const SizedBox(height: 24),
          Text(t.profileListedHeading, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(t.communityConnect, key: const Key('profileListingsFailed')),
          Align(alignment: AlignmentDirectional.centerStart, child: TextButton(key: const Key('profileListingsRetry'), onPressed: () => ref.invalidate(myListingsProvider), child: Text(t.retry))),
        ],
        if (listings.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(t.profileListedHeading, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final l in listings)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: theme.colorScheme.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.colorScheme.outlineVariant)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(l.title.of(lang), style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(l.byDefault ? t.communityListedByName : t.communityListed, key: Key('profileListed-${l.eventId}'), style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 8),
                    OutlinedButton(key: Key('profileHide-${l.eventId}'), style: E360Buttons.outline, onPressed: _hiding.contains(l.eventId) ? null : () => _hide(l.eventId), child: Text(t.communityHideMe)),
                  ]),
                ),
              ),
            ),
          if ((listingsValue?.moreEvents ?? 0) > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                listingsValue!.moreEvents == 1 ? t.profileMoreEvent(formatCount(1, lang)) : t.profileMoreEvents(formatCount(listingsValue.moreEvents, lang)),
                key: const Key('profileMoreEvents'),
                style: theme.textTheme.bodyMedium,
              ),
            ),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('profileDelete'),
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
            onPressed: _saving ? null : _delete,
            icon: const Icon(Icons.delete_outline),
            label: Text(t.profileDelete),
          ),
        ),
      ],
    ));
  }
}
