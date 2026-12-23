--!strict

local audio = require("@hati/audio")

export type AudioDevice = audio.AudioDevice
export type AudioApp = audio.AudioApp
export type AudioMixerState = audio.AudioMixerState

return audio.mixer
