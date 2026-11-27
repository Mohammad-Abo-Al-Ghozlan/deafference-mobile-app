import 'package:flutter/material.dart';

/// Every icon the app uses, in one place: outlined Material icons, so a later switch to another
/// family is one file. Icons never carry meaning alone; each sits beside a label or has one.
abstract final class AppIcons {
  static const IconData counter = Icons.record_voice_over_outlined;
  static const IconData phrasebook = Icons.menu_book_outlined;
  static const IconData signToMe = Icons.sign_language_outlined;
  static const IconData settings = Icons.settings_outlined;

  static const IconData mic = Icons.mic_none_outlined;
  static const IconData micOff = Icons.mic_off_outlined;
  static const IconData stopListening = Icons.stop_rounded;
  static const IconData keyboard = Icons.keyboard_outlined;
  static const IconData send = Icons.arrow_forward_rounded;
  static const IconData replay = Icons.replay_rounded;
  static const IconData stop = Icons.stop_circle_outlined;
  static const IconData visitor = Icons.fullscreen_rounded;
  static const IconData close = Icons.close_rounded;
  static const IconData speak = Icons.volume_up_outlined;
  static const IconData camera = Icons.videocam_outlined;
  static const IconData cameraOff = Icons.videocam_off_outlined;
  static const IconData pause = Icons.pause_rounded;
  static const IconData resume = Icons.play_arrow_rounded;
  static const IconData backspace = Icons.backspace_outlined;
  static const IconData clear = Icons.delete_outline_rounded;
  static const IconData emergency = Icons.report_outlined;
  static const IconData search = Icons.search_rounded;
  static const IconData check = Icons.check_rounded;
  static const IconData warning = Icons.warning_amber_rounded;
  static const IconData info = Icons.info_outline_rounded;
  static const IconData offline = Icons.cloud_off_outlined;
  static const IconData sync = Icons.sync_rounded;
  static const IconData copy = Icons.copy_rounded;
  static const IconData diagnostics = Icons.bug_report_outlined;
  static const IconData licences = Icons.article_outlined;
  static const IconData privacy = Icons.lock_outline_rounded;
  static const IconData hand = Icons.pan_tool_outlined;
  static const IconData openSettings = Icons.open_in_new_rounded;
  static const IconData captions = Icons.closed_caption_outlined;
}
