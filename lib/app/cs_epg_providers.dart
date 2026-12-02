/// CS EPG providers, mirroring the BS ones (bs_epg_providers).
/// Terrestrial and BS providers remain unchanged, including
/// their cache keys.
///
/// Channel logos are fetched for CS too: channelLogoDataGet
/// with broadcastingType 4 was measured on the owner's unit
/// (FW 2.60, 2026-12-02) and returned 28,516 bytes decoding
/// to 57 channel logos, in the same record shape as BS
/// (31,112 bytes / 64 logos), so the CS guide header and
/// rows ride the same logo path as the other bands.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core.dart';
import 'providers.dart';

/// Measured nasne WebAPI broadcastingType for 110-degree CS
/// digital television (FW 2.60, plan 137): channelListGet,
/// EPGVersionInfoGet and EPGGet all answer for this type, and
/// the version table behind it is the CS EPG store.
const int csBroadcastingType = 4;

final csChannelsProvider = FutureProvider.family<List<Channel>, RegisteredNasne>(
  (ref, reg) async {
    final service = ref.watch(deviceServicesProvider(reg)).deviceInfo;
    final cache = ref.watch(channelCacheProvider);
    try {
      final channels = await service.listChannels(csBroadcastingType);
      await cache.save(reg.host, csBroadcastingType, channels);
      return channels;
    } on NasneError {
      final cached = await cache.load(reg.host, csBroadcastingType);
      if (cached != null) return cached;
      rethrow;
    }
  },
);

final csEpgGuideProvider = FutureProvider.family<EpgGuide, RegisteredNasne>(
  (ref, reg) async {
    final channels = await ref.watch(csChannelsProvider(reg).future);
    return ref
        .watch(deviceServicesProvider(reg))
        .metadata
        .getProgrammeGuide(csBroadcastingType, channels);
  },
);

final csChannelLogosProvider =
    FutureProvider.family<Map<int, List<int>>, RegisteredNasne>(
  (ref, reg) async {
    try {
      return await ref
          .watch(deviceServicesProvider(reg))
          .metadata
          .getChannelLogos(csBroadcastingType);
    } on NasneError {
      return const {};
    }
  },
);
