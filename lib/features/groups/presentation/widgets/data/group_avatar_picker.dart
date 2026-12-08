import 'package:image_picker/image_picker.dart';

import 'group_repository.dart';

/// Opens the gallery. Returns null if the user cancels.
Future<AvatarImage?> pickGroupAvatar() async {
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 1024,
    imageQuality: 85,
  );
  if (file == null) return null;
  final name = file.name.toLowerCase();
  var ext = name.contains('.') ? name.split('.').last : 'jpg';
  if (ext == 'jpeg') ext = 'jpg';
  return (bytes: await file.readAsBytes(), ext: ext);
}
