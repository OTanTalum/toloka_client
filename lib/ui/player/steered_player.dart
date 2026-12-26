import 'package:media_kit/media_kit.dart';

import '../../together/room_follower.dart';

/// Плеєр, яким можуть керувати кілька людей.
///
/// Кнопки, жести й клавіші media_kit викликають плеєр самі. Під час спільного
/// перегляду ці виклики йдуть до [follower], а він уже веде відео.
class SteeredPlayer extends Player {
  SteeredPlayer(Player own) : super(platformPlayer: own.platform);

  RoomFollower? follower;

  /// Спільна швидкість: справжня трохи змінюється, щоб наздоганяти решту.
  double? sharedRate;

  @override
  PlayerState get state => switch (sharedRate) {
    final rate? => super.state.copyWith(rate: rate),
    null => super.state,
  };

  @override
  Future<void> play() => follower?.play() ?? super.play();

  @override
  Future<void> pause() => follower?.pause() ?? super.pause();

  @override
  Future<void> playOrPause() => follower?.playOrPause() ?? super.playOrPause();

  @override
  Future<void> seek(Duration duration) =>
      follower?.seek(duration) ?? super.seek(duration);

  @override
  Future<void> setRate(double rate) =>
      follower?.setRate(rate) ?? super.setRate(rate);
}

/// Відео цього пристрою для [RoomFollower], повз [SteeredPlayer].
class PlayerRoomVideo implements RoomVideo {
  const PlayerRoomVideo(this._platform);

  final PlatformPlayer _platform;

  /// На самому початку mpv може показувати час трохи менший за нуль.
  @override
  Duration get position {
    final position = _platform.state.position;
    return position.isNegative ? Duration.zero : position;
  }

  @override
  Duration get duration => _platform.state.duration;
  @override
  Duration get buffered => _platform.state.buffer;
  @override
  bool get playing => _platform.state.playing;
  @override
  bool get buffering => _platform.state.buffering;
  @override
  bool get completed => _platform.state.completed;

  @override
  Future<void> play() => _platform.play();
  @override
  Future<void> pause() => _platform.pause();
  @override
  Future<void> seek(Duration position) => _platform.seek(position);
  @override
  Future<void> setRate(double rate) => _platform.setRate(rate);

  @override
  Future<({bool seeking, bool full})> probe() async {
    if (_platform case final NativePlayer native) {
      return (
        seeking: await native.getProperty('seeking') == 'yes',
        full: await native.getProperty('demuxer-cache-idle') == 'yes',
      );
    }
    return (seeking: false, full: false);
  }
}
