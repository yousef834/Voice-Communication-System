function L = voice_lib()
% VOICE_LIB  public API for settings and voice-processing functions.
P = voice_processing();
L = P;
L.settings = @settings;
end
function P = settings()
P.methods = {'PAM', 'PWM', 'PPM', 'PCM', 'DM'};
P.fs = 8000;
P.Ns = 64;
P.nbits = 8;
P.dm_osr = 4;
P.dm_step = 0.14;
P.snr_db = 10;
P.play = true;
end
