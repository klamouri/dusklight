#include "dusk/ios_external_display.hpp"

#include <dolphin/vi.h>
#include "dusk/logging.h"
#include "dusk/settings.h"
#include "m_Do/m_Do_machine.h"

namespace dusk::ios {
namespace {
int sExternalDisplayHeight = 0;
}  // namespace

void SetExternalDisplayRenderHeight(int pixelHeight) {
    sExternalDisplayHeight = pixelHeight;
    applyInternalResolutionScale(getSettings().game.internalResolutionScale.getValue());
}

bool ApplyExternalDisplayRenderHeight() {
    const u16 efbHeight = mDoMch_render_c::getEfbHeight();
    if (sExternalDisplayHeight <= 0 || efbHeight == 0) {
        return false;
    }
    const float scale = static_cast<float>(sExternalDisplayHeight) / static_cast<float>(efbHeight);
    VISetFrameBufferScale(scale);
    DuskLog.info("External display render height {} (internal resolution scale {:.2f})",
        sExternalDisplayHeight, scale);
    return true;
}

}  // namespace dusk::ios
