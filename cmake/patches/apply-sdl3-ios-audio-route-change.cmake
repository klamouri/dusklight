if (NOT DEFINED SDL_SOURCE_DIR)
  message(FATAL_ERROR "SDL_SOURCE_DIR is required")
endif ()

set(_coreaudio "${SDL_SOURCE_DIR}/src/audio/coreaudio/SDL_coreaudio.m")
if (NOT EXISTS "${_coreaudio}")
  message(FATAL_ERROR "SDL CoreAudio source is missing: ${_coreaudio}")
endif ()

file(READ "${_coreaudio}" _source)
string(FIND "${_source}" "ObserveAudioRouteChanges" _already_patched)
if (NOT _already_patched EQUAL -1)
  message(STATUS "SDL3 iOS audio route change patch already applied")
  return()
endif ()

file(READ "${CMAKE_CURRENT_LIST_DIR}/sdl3-ios-audio-route-change.m" _snippet)

set(_listener_anchor "@interface SDLInterruptionListener : NSObject")
set(_init_anchor "    impl->OnlyHasDefaultRecordingDevice = true;\n#endif")
set(_deinit_anchor "DefaultRecordingDeviceChangedNotification, NULL);\n#endif\n}")
foreach (_anchor IN ITEMS _listener_anchor _init_anchor _deinit_anchor)
  string(FIND "${_source}" "${${_anchor}}" _site)
  if (_site EQUAL -1)
    message(FATAL_ERROR "Failed to apply SDL3 iOS audio route change patch: ${_anchor} not found")
  endif ()
endforeach ()

string(REPLACE "${_listener_anchor}" "${_snippet}${_listener_anchor}" _source "${_source}")
string(REPLACE "${_init_anchor}"
  "    impl->OnlyHasDefaultRecordingDevice = true;\n    ObserveAudioRouteChanges();\n#endif"
  _source "${_source}")
string(REPLACE "${_deinit_anchor}"
  "DefaultRecordingDeviceChangedNotification, NULL);\n#else\n    StopObservingAudioRouteChanges();\n#endif\n}"
  _source "${_source}")
file(WRITE "${_coreaudio}" "${_source}")
message(STATUS "Applied SDL3 iOS audio route change patch")
