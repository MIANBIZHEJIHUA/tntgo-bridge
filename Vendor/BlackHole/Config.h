/*
 * Modified from BlackHole v0.7.1 in 2026 for TNT Go Bridge.
 * SPDX-License-Identifier: GPL-3.0-only
 * See Vendor/BlackHole/README.md and LICENSES/BlackHole-GPLv3.txt.
 */
#ifndef TNTGoDriverAudio_BlackHole_Config_h
#define TNTGoDriverAudio_BlackHole_Config_h

#define BlackHole_Create TNTGoDriverAudio_Create
#define kDriver_Name "TNTGoDriverAudio"
#define kPlugIn_BundleID "com.tntgo.macdriver.audio"
#define kPlugIn_Icon ""
#define kHas_Driver_Name_Format false
#define kDevice_Name "TNT Go 音量"
#define kDevice2_Name "TNT Go 音量 Mirror"
#define kDevice_IsHidden false
#define kDevice2_IsHidden true
#define kDevice_HasInput false
#define kDevice_HasOutput true
#define kDevice2_HasInput false
#define kDevice2_HasOutput true
#define kNumber_Of_Channels 2
#define kEnableVolumeControl true
#define kCanBeDefaultDevice true
#define kCanBeDefaultSystemDevice true
/* The shared audio ring and the physical USB output both run at 48 kHz. */
#define kSampleRates 48000.0

#endif
