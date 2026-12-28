import 'package:remixicon/remixicon.dart';

/// Semantic icon vocabulary used by Echo's current interface.
///
/// Directional navigation uses `EchoIcon` to mirror the Remix glyph in RTL.
/// Transport and active states are solid. Adjacent utility actions use lines.
abstract final class AppIcons {
  // Navigation.
  static const back = Remix.arrow_left_s_line;
  static const forward = Remix.arrow_right_s_line;
  static const close = Remix.close_line;
  static const chevronRight = Remix.arrow_right_s_line;
  static const chevronDown = Remix.arrow_down_s_line;
  static const chevronUp = Remix.arrow_up_s_line;

  // App destinations and global actions.
  static const home = Remix.home_8_line;
  static const homeFilled = Remix.home_8_fill;
  static const discover = Remix.compass_discover_line;
  static const discoverFilled = Remix.compass_discover_fill;
  static const library = Remix.folder_music_line;
  static const libraryFilled = Remix.folder_music_fill;
  static const profile = Remix.account_circle_line;
  static const profileFilled = Remix.account_circle_fill;
  static const settings = Remix.settings_4_line;
  static const search = Remix.search_2_line;
  static const more = Remix.more_2_line;

  // Playback and listening modes.
  static const play = Remix.play_large_fill;
  static const playCircleOutline = Remix.play_circle_line;
  static const pause = Remix.pause_large_fill;
  static const previous = Remix.skip_back_mini_fill;
  static const next = Remix.skip_forward_mini_fill;
  static const shuffle = Remix.shuffle_line;
  static const repeat = Remix.repeat_2_line;
  static const repeatOne = Remix.repeat_one_line;
  static const queue = Remix.list_ordered_2;
  static const locateCurrent = Remix.map_pin_2_line;
  static const restorePlayback = Remix.arrow_go_back_line;
  static const queueAdd = Remix.menu_add_line;
  static const playlist = Remix.play_list_2_line;
  static const playlistAdd = Remix.play_list_add_line;
  static const lyrics = Remix.chat_quote_line;
  static const lyricsFilled = Remix.chat_quote_fill;
  static const equalizer = Remix.equalizer_2_line;
  static const headphones = Remix.headphone_line;

  // Media and collection state.
  static const album = Remix.disc_fill;
  static const albumOutline = Remix.disc_line;
  static const music = Remix.music_2_line;
  static const musicFilled = Remix.music_2_fill;
  static const image = Remix.image_circle_line;
  static const brokenImage = Remix.file_damage_line;
  static const heart = Remix.heart_3_fill;
  static const heartOutline = Remix.heart_3_line;
  static const bookmark = Remix.bookmark_line;
  static const history = Remix.history_line;
  static const folderOpen = Remix.folder_open_line;
  static const fileText = Remix.file_list_3_line;
  static const fileSearch = Remix.file_scan_line;

  // Transfer and availability state.
  static const download = Remix.download_2_fill;
  static const downloadOutline = Remix.download_2_line;
  static const downloadCloud = Remix.download_cloud_2_line;
  static const offline = Remix.folder_download_line;
  static const cloud = Remix.cloud_fill;
  static const cloudOutline = Remix.cloud_line;
  static const cloudOff = Remix.cloud_off_line;
  static const wifi = Remix.signal_wifi_3_line;
  static const wifiOff = Remix.signal_wifi_off_line;
  static const signal = Remix.signal_cellular_2_line;
  static const signalTower = Remix.base_station_line;

  // Selection and editing.
  static const add = Remix.add_large_line;
  static const addCircle = Remix.add_circle_line;
  static const check = Remix.check_fill;
  static const checkCircle = Remix.checkbox_circle_fill;
  static const checkCircleOutline = Remix.checkbox_circle_line;
  static const radio = Remix.radio_button_line;
  static const radioSelected = Remix.radio_button_fill;
  static const selectAll = Remix.list_check_3;
  static const edit = Remix.edit_line;
  static const copy = Remix.file_copy_line;
  static const paste = Remix.clipboard_line;
  static const editNote = Remix.file_edit_line;
  static const delete = Remix.delete_bin_6_line;
  static const clearAll = Remix.eraser_line;
  static const removeCircle = Remix.checkbox_indeterminate_line;
  static const save = Remix.save_2_line;
  static const dragHandle = Remix.menu_line;
  static const sort = Remix.sort_alphabet_asc;
  static const tune = Remix.equalizer_line;
  static const refresh = Remix.restart_line;

  // Feedback, identity, and configuration.
  static const info = Remix.information_2_line;
  static const help = Remix.question_answer_line;
  static const warning = Remix.alert_line;
  static const error = Remix.close_circle_line;
  static const people = Remix.group_3_line;
  static const analytics = Remix.bar_chart_box_line;
  static const chart = Remix.area_chart_line;
  static const shield = Remix.shield_check_line;
  static const key = Remix.key_2_line;
  static const eye = Remix.eye_line;
  static const eyeOff = Remix.eye_off_line;
  static const route = Remix.road_map_line;
  static const router = Remix.router_line;
  static const storage = Remix.hard_drive_3_line;
  static const sdCard = Remix.sd_card_mini_line;
  static const timer = Remix.timer_2_line;
  static const time = Remix.time_line;
  static const quality = Remix.speed_line;
  static const appearance = Remix.contrast_2_line;
  static const darkMode = Remix.moon_line;
}
