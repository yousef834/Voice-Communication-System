function L = voice_lib()
% VOICE_LIB  = "Voice Library": every signal-processing function of the project.
%
% HOW TO USE IT
%   L = voice_lib();                 % get the toolbox (a struct of functions)
%   P = L.settings();                % settings
%   y = L.run_link('PCM', x, P, 10); % send voice x through a 10 dB channel
%
% Why a "struct of functions"?  MATLAB lets one file hold many small
% functions, but only the first one can be called from outside. So the first
% function hands out the others in a box (the struct L). main.m and
% dashboard.m both use this same box.
%
% ---------------------------------------------------------------------------
% WHAT THE NAMES STAND FOR (glossary)
%   PAM  Pulse Amplitude Modulation  - pulse HEIGHT carries the sample
%   PWM  Pulse Width Modulation      - pulse WIDTH  carries the sample
%   PPM  Pulse Position Modulation   - pulse START TIME carries the sample
%   PCM  Pulse Code Modulation       - sample -> number -> bits (0/1)
%   DM   Delta Modulation            - 1 bit per step: "go up" or "go down"
%   tx   transmitter (sends)         rx   receiver (listens)
%   fs   sampling frequency (samples per second)
%   Ns   number of channel samples per message sample
%   Tb   "bit time" = channel samples used to send one bit
%   NRZ  Non-Return-to-Zero: bit 1 = +1 level, bit 0 = -1 level
%   FIR  Finite Impulse Response (a kind of digital filter)
%   SNR  Signal-to-Noise Ratio in dB (bigger = cleaner)
%   MSE  Mean Squared Error (smaller = closer to the original)
%   BER  Bit Error Rate (fraction of bits received wrong)
%   DC   the constant (average) part of a signal
%   OSR  OverSampling Ratio (how many times faster than fs we work)
%   WAV  the audio file format
% ---------------------------------------------------------------------------

L.settings       = @settings;
L.prepare_signal = @prepare_signal;
L.record_voice   = @record_voice;
L.lowpass_fir    = @lowpass_fir;
L.run_link       = @run_link;
L.metrics        = @metrics;
end


%% ======================================================================
%% 1) SETTINGS - change numbers here and nowhere else
%% ======================================================================
function P = settings()
% SETTINGS  returns all system settings in one struct P (P = "Parameters").
P.methods = {'PAM', 'PWM', 'PPM', 'PCM', 'DM'};  % the 5 methods we compare
P.fs      = 8000;   % message sampling rate in Hz (telephone-quality voice)
P.Ns      = 64;     % channel samples per message sample (64*8000 = 512 kHz)
P.nbits   = 8;      % PCM: bits per sample (8 bits = 256 levels)
P.dm_osr  = 4;      % DM : bits sent per message sample (oversampling ratio)
P.dm_step = 0.14;   % DM : size of one staircase step
P.snr_db  = 10;     % channel SNR in dB = 20*log10(pulse peak / noise std)
P.play    = true;   % play the audio at the end of main? (true/false)
end


%% ======================================================================
%% 2) INPUT SIGNAL
%% ======================================================================
function [x, src] = prepare_signal(file, fs)
% PREPARE_SIGNAL  loads a voice file and makes it ready for the system.
%   file : name of the WAV file (e.g. 'voice.wav')
%   fs   : wanted sampling rate in Hz
%   x    : voice as a column vector, values between -1 and 1
%   src  : text that says where the signal came from
% Steps: mono -> resample to fs -> remove DC -> scale to [-1, 1].
% If the file is missing, a synthetic "speech-like" test signal is made.
if exist(file, 'file')
    [v, f0] = audioread(file);            % f0 = sampling rate of the file
    v = mean(v, 2);                       % stereo -> mono (average channels)
    if f0 ~= fs                           % resample to the system rate
        if f0 > fs
            v = lowpass_fir(v, 0.45*fs, f0);   % anti-alias filter first
        end
        t_new = (0:floor((numel(v)-1)*fs/f0))' / fs;   % new time points
        v = interp1((0:numel(v)-1)'/f0, v, t_new, 'spline');
    end
    src = file;
else
    % Synthetic signal: a pitch (buzz) shaped by two moving "formants"
    % (resonances of the mouth), switched on/off like syllables.
    t = (0:6*fs-1)' / fs;                 % 6 seconds
    f_pitch = 120 + 20*sin(2*pi*0.7*t);   % voice pitch, wobbling around 120 Hz
    ph = 2*pi*cumsum(f_pitch)/fs;         % phase of the pitch
    F1 = 500  + 250*sin(2*pi*0.9*t);      % first formant
    F2 = 1500 + 500*sin(2*pi*0.6*t + 1);  % second formant
    v = zeros(size(t));
    for h = 1:25                          % add 25 harmonics of the pitch
        f = h * f_pitch;
        g = exp(-((f-F1)/150).^2) + 0.6*exp(-((f-F2)/220).^2) + 0.02;
        v = v + g .* sin(h*ph);
    end
    v = v .* max(0, sin(2*pi*1.5*t)).^0.6;   % syllables and pauses
    src = 'synthetic test signal (voice.wav not found)';
end
v = v(:) - mean(v);                       % remove the DC offset
x = v / max(abs(v) + eps);                % scale so the peak is 1
end

function record_voice()
% RECORD_VOICE  records 7 seconds from the microphone into voice.wav.
fs = 44100; T = 7;                        % record at 44.1 kHz for 7 s
r = audiorecorder(fs, 16, 1);             % 16-bit, 1 channel (mono)
disp('Speak now...'); recordblocking(r, T); disp('Done.');
v = getaudiodata(r);
audiowrite('voice.wav', v, fs);
sound(v, fs);
end


%% ======================================================================
%% 3) FILTER
%% ======================================================================
function y = lowpass_fir(x, fc, fs)
% LOWPASS_FIR  removes all frequencies above fc (a low-pass filter).
%   x  : signal      fc : cut-off frequency (Hz)      fs : sampling rate (Hz)
% It is a "windowed-sinc FIR" filter: an ideal sinc-shaped filter, cut to a
% finite length and smoothed with a Hamming window. The output is shifted
% back so it has no delay.
N = 2*round(4*fs/fc)*4 + 1;               % filter length (odd number)
n = (-(N-1)/2:(N-1)/2)';                  % symmetric index around zero
a = 2*fc/fs*n;
h = ones(size(n));                        % sinc(a) = sin(pi*a)/(pi*a) ...
nz = a ~= 0;                              % ... which equals 1 at a = 0
h(nz) = sin(pi*a(nz)) ./ (pi*a(nz));
h = h .* (0.54 + 0.46*cos(2*pi*n/(N-1))); % Hamming window
h = h / sum(h);                           % gain = 1 at 0 Hz
x = x(:);
y = conv(x, h);                           % filter = convolution
y = y((N-1)/2 + (1:numel(x)));            % remove the filter delay
end


%% ======================================================================
%% 4) CHANNEL
%% ======================================================================
function r = channel(s, snr_db)
% CHANNEL  adds white Gaussian noise (random hiss) to the sent signal s.
% Every pulse peak is 1, so SNR = 20*log10(1/sigma) -> sigma = 10^(-SNR/20).
% All methods get the same noise level, so the comparison is fair.
% snr_db = Inf means a perfect channel (no noise).
if isinf(snr_db)
    r = s;
else
    r = s + 10^(-snr_db/20) * randn(size(s));
end
end


%% ======================================================================
%% 5) ANALOG PULSE METHODS: PAM, PWM, PPM
%%    (one time slot of Ns channel samples = one message sample)
%% ======================================================================
function s = pulse_tx(name, x, Ns)
% PULSE_TX  transmitter for PAM / PWM / PPM: one pulse per message sample.
%   name : 'PAM', 'PWM' or 'PPM'      x : samples in [-1, 1]
%   Ns   : channel samples per slot   s : transmitted signal (column)
% First each sample is mapped to m in 0..1. Then m controls:
%   PAM -> pulse height   (0.2 .. 1), fixed width Ns/2
%   PWM -> pulse width    (Ns/8 .. 7*Ns/8), fixed height 1
%   PPM -> pulse position (start 0 .. 3*Ns/4), fixed width Ns/8, height 1
% Pulse edges may fall between channel samples; the edge sample is then
% "partly on" (value between 0 and 1) so the timing is not rounded.
x = x(:).';                               % row of samples
m = (x + 1) / 2;                          % map [-1,1] -> [0,1]
n = (0:Ns-1)';                            % position inside one slot
switch name
    case 'PAM'
        s = double(n < Ns/2) * (0.2 + 0.8*m);
    case 'PWM'
        w = Ns/8 + 0.75*Ns*m;             % pulse width of each sample
        s = min(max(bsxfun(@minus, w, n), 0), 1);
    case 'PPM'
        W = Ns/8;                         % fixed pulse width
        p = 0.75*Ns*m;                    % pulse start of each sample
        a = bsxfun(@minus, n + 1, p);     % how far past the pulse start
        b = bsxfun(@minus, p + W, n);     % how far before the pulse end
        s = min(max(min(a, b), 0), 1);
end
s = reshape(s, [], 1);                    % slots one after another
end

function x = pulse_rx(name, r, Ns)
% PULSE_RX  receiver for PAM / PWM / PPM: measure each noisy pulse and undo
% the mapping done by pulse_tx.   r : received signal   x : estimated samples
R = reshape(r, Ns, []);                   % column i = time slot of sample i
L = size(R, 2);
switch name
    case 'PAM'
        % average over the pulse part: averaging cancels most of the noise
        A = mean(R(1:Ns/2, :), 1);
        m = (A - 0.2) / 0.8;              % undo the height mapping
    case 'PWM'
        % the running sum of (R-0.5) rises while the pulse is on and falls
        % after it: its maximum marks the trailing edge of the pulse
        [~, k] = max(cumsum(R - 0.5, 1), [], 1);
        k = min(max(k, 2), Ns-1);
        w = zeros(1, L);
        for i = 1:L
            w(i) = (k(i) - 2) + sum(R(k(i)-1:k(i)+1, i));  % refine the edge
        end
        m = (w - Ns/8) / (0.75*Ns);       % undo the width mapping
    case 'PPM'
        W = Ns/8;
        % matched filter: a moving sum of W samples is largest when it
        % sits exactly on the pulse
        C = filter(ones(W, 1), 1, R);
        [~, k] = max(C(W:end, :), [], 1); % coarse start of the pulse
        p = zeros(1, L);
        for i = 1:L
            idx = (max(k(i)-1, 1) : min(k(i)+W, Ns))';   % samples near pulse
            v = min(max(R(idx, i), 0), 1);
            v(v < 0.25 & (idx < k(i) | idx >= k(i)+W)) = 0; % drop weak noise
            c = sum((idx - 0.5) .* v) / max(sum(v), eps);   % pulse centre
            p(i) = c - W/2;               % start = centre - half width
        end
        m = p / (0.75*Ns);                % undo the position mapping
end
x = min(max(2*m(:) - 1, -1), 1);          % back to [-1, 1]
end


%% ======================================================================
%% 6) DIGITAL METHODS: PCM and DM  (they send bits)
%% ======================================================================
function s = bits_to_signal(bits, Tb)
% BITS_TO_SIGNAL  NRZ line code: bit 1 -> +1, bit 0 -> -1, each bit is held
% for Tb channel samples.
s = reshape(repmat((2*bits(:).' - 1), Tb, 1), [], 1);
end

function bits = signal_to_bits(r, Tb)
% SIGNAL_TO_BITS  decide each bit: add up the Tb samples of the slot
% (adding cancels noise); positive sum -> 1, otherwise 0.
bits = double(sum(reshape(r, Tb, []), 1).' > 0);
end

function [s, bits, xq] = pcm_tx(x, P)
% PCM_TX  PCM transmitter. Steps:
%   1) quantize: round each sample to the nearest of 2^nbits levels
%   2) write each level number as nbits bits (most significant bit first)
%   3) send the bits as +1/-1 pulses
%   bits : the sent bits       xq : the quantized samples
N = P.nbits;
levels = 2^N;
D = 2 / levels;                           % distance between two levels
q = min(max(floor((x(:) + 1) / D), 0), levels - 1);   % level number 0..levels-1
xq = -1 + (q + 0.5) * D;                  % value of that level
Bm = rem(floor(q * 2.^-(N-1:-1:0)), 2);   % one row of N bits per sample
bits = reshape(Bm.', [], 1);              % all bits in one column
s = bits_to_signal(bits, P.Ns / N);       % Ns channel samples hold N bits
end

function [x, bits] = pcm_rx(r, P)
% PCM_RX  PCM receiver: decide the bits, group them in words of nbits,
% turn each word back into a level number and then into a sample value.
N = P.nbits;
D = 2 / 2^N;
bits = signal_to_bits(r, P.Ns / N);
Bm = reshape(bits, N, []).';              % one row per sample
q = Bm * (2.^(N-1:-1:0))';                % binary -> number
x = -1 + (q + 0.5) * D;
end

function [s, bits, stair] = dm_tx(x, P)
% DM_TX  Delta Modulation transmitter. We keep a "staircase" that tries to
% follow the signal: signal above stair -> send 1 and step UP;
% signal below stair -> send 0 and step DOWN. Only 1 bit per step.
%   stair : the staircase (used for plots)
K = P.dm_osr;                             % bits per message sample
n = numel(x);
% DM needs a fast signal, so make a K-times faster copy of x
% (insert zeros, then smooth with a low-pass filter)
up = zeros(K*n, 1);
up(1:K:end) = x;
up = K * lowpass_fir(up, 3600, K*P.fs);
bits  = zeros(K*n, 1);
stair = zeros(K*n, 1);
acc = 0;                                  % current height of the staircase
for i = 1:K*n
    if up(i) >= acc
        bits(i) = 1;  acc = acc + P.dm_step;
    else
        bits(i) = 0;  acc = acc - P.dm_step;
    end
    stair(i) = acc;
end
s = bits_to_signal(bits, P.Ns / K);
end

function [x, bits] = dm_rx(r, P)
% DM_RX  DM receiver: decide the bits, then rebuild the staircase by adding
% +step for a 1 and -step for a 0 (an "integrator"). The 0.999 factor is a
% tiny leak so a wrong bit slowly fades instead of shifting everything.
% The result is K times faster than the message; run_link slows it down.
bits = signal_to_bits(r, P.Ns / P.dm_osr);
x = zeros(size(bits));
acc = 0;
for i = 1:numel(bits)
    acc = 0.999 * acc + P.dm_step * (2*bits(i) - 1);
    x(i) = acc;
end
end


%% ======================================================================
%% 7) ONE COMPLETE LINK + QUALITY
%% ======================================================================
function [y, ber, d] = run_link(name, x, P, snr_db)
% RUN_LINK  sends voice x through one complete link:
%   transmitter -> channel (noise) -> receiver -> low-pass filter -> voice out
%   name   : 'PAM', 'PWM', 'PPM', 'PCM' or 'DM'
%   snr_db : channel SNR in dB (Inf = no noise)
%   y      : recovered voice (same length as x)
%   ber    : bit error rate (NaN for the analog methods PAM/PWM/PPM)
%   d      : extra signals for plots: d.tx (sent), d.rx (received),
%            d.stair (DM staircase, DM only)
ber = NaN;
n = numel(x);
d.stair = [];
switch name
    case {'PAM', 'PWM', 'PPM'}
        s  = pulse_tx(name, x, P.Ns);
        r  = channel(s, snr_db);
        xr = pulse_rx(name, r, P.Ns);
        y  = lowpass_fir(xr, 3400, P.fs);       % keep only voice band
    case 'PCM'
        [s, bits] = pcm_tx(x, P);
        r  = channel(s, snr_db);
        [xr, bits_hat] = pcm_rx(r, P);
        ber = mean(bits ~= bits_hat);           % fraction of wrong bits
        y  = lowpass_fir(xr, 3400, P.fs);
    case 'DM'
        [s, bits, stair] = dm_tx(x, P);
        r  = channel(s, snr_db);
        [xr, bits_hat] = dm_rx(r, P);
        ber = mean(bits ~= bits_hat);
        y  = lowpass_fir(xr, 3400, P.fs * P.dm_osr);
        y  = y(1:P.dm_osr:end);                 % back to the message rate
        d.stair = stair;
    otherwise
        error('Unknown method: %s', name);
end
y = y(1:n);
d.tx = s;
d.rx = r;
end

function [mse, snr_db] = metrics(ref, y)
% METRICS  compares recovered voice y with the reference (the original
% limited to 3.4 kHz, the best any link can do).
%   mse    : Mean Squared Error          snr_db : output SNR in dB
e = ref(:) - y(:);                        % error signal
mse = mean(e.^2);
snr_db = 10*log10(mean(ref.^2) / (mse + eps));   % signal power / error power
end
