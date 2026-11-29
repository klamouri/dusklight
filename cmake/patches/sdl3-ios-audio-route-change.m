static id route_change_observer = nil;
static id became_active_observer = nil;
static NSUInteger route_change_count = 0;
static bool route_change_retry = false;
static void *default_playback_handle = (void *)((size_t)0x1);
static void *default_recording_handle = (void *)((size_t)0x2);
static size_t next_default_handle = 0x3;

static void ReplaceDefaultAudioDevice(bool recording)
{
    void **handle = recording ? &default_recording_handle : &default_playback_handle;
    SDL_AudioDevice *old_device = SDL_FindPhysicalAudioDeviceByHandle(*handle);
    if (old_device == NULL || old_device->hidden == NULL) {
        return;
    }

    void *new_handle = (void *)next_default_handle++;
    SDL_AudioDevice *new_device = SDL_AddAudioDevice(recording, recording ? DEFAULT_RECORDING_DEVNAME : DEFAULT_PLAYBACK_DEVNAME, NULL, new_handle);
    if (new_device == NULL) {
        route_change_retry = true;
        return;
    }
    SDL_DefaultAudioDeviceChanged(new_device);
    if (new_device->hidden == NULL) {
        SDL_DefaultAudioDeviceChanged(old_device);
        SDL_AudioDeviceDisconnected(new_device);
        route_change_retry = true;
        return;
    }
    *handle = new_handle;
    SDL_AudioDeviceDisconnected(old_device);
}

static void ReplaceDefaultAudioDevices(void)
{
    route_change_retry = false;
    ReplaceDefaultAudioDevice(false);
    ReplaceDefaultAudioDevice(true);
}

static void ObserveAudioRouteChanges(void)
{
    route_change_observer = [[NSNotificationCenter defaultCenter]
        addObserverForName:AVAudioSessionRouteChangeNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
                  const NSUInteger reason = [note.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue];
                  if (reason != AVAudioSessionRouteChangeReasonNewDeviceAvailable &&
                      reason != AVAudioSessionRouteChangeReasonOldDeviceUnavailable) {
                      return;
                  }
                  const NSUInteger change = ++route_change_count;
                  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
                    if (change == route_change_count && route_change_observer != nil) {
                        ReplaceDefaultAudioDevices();
                    }
                  });
                }];
    became_active_observer = [[NSNotificationCenter defaultCenter]
        addObserverForName:UIApplicationDidBecomeActiveNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
                  if (route_change_retry) {
                      ReplaceDefaultAudioDevices();
                  }
                }];
}

static void StopObservingAudioRouteChanges(void)
{
    if (route_change_observer != nil) {
        [[NSNotificationCenter defaultCenter] removeObserver:route_change_observer];
        route_change_observer = nil;
    }
    if (became_active_observer != nil) {
        [[NSNotificationCenter defaultCenter] removeObserver:became_active_observer];
        became_active_observer = nil;
    }
    route_change_retry = false;
    default_playback_handle = (void *)((size_t)0x1);
    default_recording_handle = (void *)((size_t)0x2);
    next_default_handle = 0x3;
}

