function L = voice_processing()
% VOICE_PROCESSING  signal-processing implementation behind voice_lib.
L.prepare_signal = @prepare_signal;
L.record_voice = @record_voice;
L.lowpass_fir = @lowpass_fir;
L.run_link = @run_link;
L.metrics = @metrics;
end

function [x, src] = prepare_signal(file, fs)
if exist(file, 'file')
    [v, f0] = audioread(file);
    v = mean(v, 2);
    if f0 ~= fs
        if f0 > fs
            v = lowpass_fir(v, 0.45*fs, f0);
        end
        t_new = (0:floor((numel(v)-1)*fs/f0))' / fs;
        v = interp1((0:numel(v)-1)'/f0, v, t_new, 'spline');
    end
    src = file;
else
    t = (0:6*fs-1)' / fs;
    f_pitch = 120 + 20*sin(2*pi*0.7*t);
    ph = 2*pi*cumsum(f_pitch)/fs;
    F1 = 500 + 250*sin(2*pi*0.9*t);
    F2 = 1500 + 500*sin(2*pi*0.6*t + 1);
    v = zeros(size(t));
    for h = 1:25
        f = h * f_pitch;
        g = exp(-((f-F1)/150).^2) + 0.6*exp(-((f-F2)/220).^2) + 0.02;
        v = v + g .* sin(h*ph);
    end
    v = v .* max(0, sin(2*pi*1.5*t)).^0.6;
    src = 'synthetic test signal (voice.wav not found)';
end
v = v(:) - mean(v);
x = v / max(abs(v) + eps);
end

function record_voice()
fs = 44100; T = 7;
r = audiorecorder(fs, 16, 1);
disp('Speak now...'); recordblocking(r, T); disp('Done.');
v = getaudiodata(r);
audiowrite('voice.wav', v, fs);
sound(v, fs);
end

function y = lowpass_fir(x, fc, fs)
N = 2*round(4*fs/fc)*4 + 1;
n = (-(N-1)/2:(N-1)/2)';
a = 2*fc/fs*n;
h = ones(size(n));
nz = a ~= 0;
h(nz) = sin(pi*a(nz)) ./ (pi*a(nz));
h = h .* (0.54 + 0.46*cos(2*pi*n/(N-1)));
h = h / sum(h);
x = x(:);
y = conv(x, h);
y = y((N-1)/2 + (1:numel(x)));
end

function r = channel(s, snr_db)
if isinf(snr_db)
    r = s;
else
    r = s + 10^(-snr_db/20) * randn(size(s));
end
end

function s = pulse_tx(name, x, Ns)
x = x(:).';
m = (x + 1) / 2;
n = (0:Ns-1)';
switch name
    case 'PAM'
        s = double(n < Ns/2) * (0.2 + 0.8*m);
    case 'PWM'
        w = Ns/8 + 0.75*Ns*m;
        s = min(max(bsxfun(@minus, w, n), 0), 1);
    case 'PPM'
        W = Ns/8;
        p = 0.75*Ns*m;
        a = bsxfun(@minus, n + 1, p);
        b = bsxfun(@minus, p + W, n);
        s = min(max(min(a, b), 0), 1);
end
s = reshape(s, [], 1);
end

function x = pulse_rx(name, r, Ns)
R = reshape(r, Ns, []);
L = size(R, 2);
switch name
    case 'PAM'
        A = mean(R(1:Ns/2, :), 1);
        m = (A - 0.2) / 0.8;
    case 'PWM'
        [~, k] = max(cumsum(R - 0.5, 1), [], 1);
        k = min(max(k, 2), Ns-1);
        w = zeros(1, L);
        for i = 1:L
            w(i) = (k(i) - 2) + sum(R(k(i)-1:k(i)+1, i));
        end
        m = (w - Ns/8) / (0.75*Ns);
    case 'PPM'
        W = Ns/8;
        C = filter(ones(W, 1), 1, R);
        [~, k] = max(C(W:end, :), [], 1);
        p = zeros(1, L);
        for i = 1:L
            idx = (max(k(i)-1, 1) : min(k(i)+W, Ns))';
            v = min(max(R(idx, i), 0), 1);
            v(v < 0.25 & (idx < k(i) | idx >= k(i)+W)) = 0;
            c = sum((idx - 0.5) .* v) / max(sum(v), eps);
            p(i) = c - W/2;
        end
        m = p / (0.75*Ns);
end
x = min(max(2*m(:) - 1, -1), 1);
end

function s = bits_to_signal(bits, Tb)
s = reshape(repmat((2*bits(:).' - 1), Tb, 1), [], 1);
end

function bits = signal_to_bits(r, Tb)
bits = double(sum(reshape(r, Tb, []), 1).' > 0);
end

function [s, bits, xq] = pcm_tx(x, P)
N = P.nbits;
levels = 2^N;
D = 2 / levels;
q = min(max(floor((x(:) + 1) / D), 0), levels - 1);
xq = -1 + (q + 0.5) * D;
Bm = rem(floor(q * 2.^-(N-1:-1:0)), 2);
bits = reshape(Bm.', [], 1);
s = bits_to_signal(bits, P.Ns / N);
end

function [x, bits] = pcm_rx(r, P)
N = P.nbits;
D = 2 / 2^N;
bits = signal_to_bits(r, P.Ns / N);
Bm = reshape(bits, N, []).';
q = Bm * (2.^(N-1:-1:0))';
x = -1 + (q + 0.5) * D;
end

function [s, bits, stair] = dm_tx(x, P)
K = P.dm_osr;
n = numel(x);
up = zeros(K*n, 1);
up(1:K:end) = x;
up = K * lowpass_fir(up, 3600, K*P.fs);
bits = zeros(K*n, 1);
stair = zeros(K*n, 1);
acc = 0;
for i = 1:K*n
    if up(i) >= acc
        bits(i) = 1; acc = acc + P.dm_step;
    else
        bits(i) = 0; acc = acc - P.dm_step;
    end
    stair(i) = acc;
end
s = bits_to_signal(bits, P.Ns / K);
end

function [x, bits] = dm_rx(r, P)
bits = signal_to_bits(r, P.Ns / P.dm_osr);
x = zeros(size(bits));
acc = 0;
for i = 1:numel(bits)
    acc = 0.999 * acc + P.dm_step * (2*bits(i) - 1);
    x(i) = acc;
end
end

function [y, ber, d] = run_link(name, x, P, snr_db)
ber = NaN;
n = numel(x);
d.stair = [];
switch name
    case {'PAM', 'PWM', 'PPM'}
        s = pulse_tx(name, x, P.Ns);
        r = channel(s, snr_db);
        xr = pulse_rx(name, r, P.Ns);
        y = lowpass_fir(xr, 3400, P.fs);
    case 'PCM'
        [s, bits] = pcm_tx(x, P);
        r = channel(s, snr_db);
        [xr, bits_hat] = pcm_rx(r, P);
        ber = mean(bits ~= bits_hat);
        y = lowpass_fir(xr, 3400, P.fs);
    case 'DM'
        [s, bits, stair] = dm_tx(x, P);
        r = channel(s, snr_db);
        [xr, bits_hat] = dm_rx(r, P);
        ber = mean(bits ~= bits_hat);
        y = lowpass_fir(xr, 3400, P.fs * P.dm_osr);
        y = y(1:P.dm_osr:end);
        d.stair = stair;
    otherwise
        error('Unknown method: %s', name);
end
y = y(1:n);
d.tx = s;
d.rx = r;
end

function [mse, snr_db] = metrics(ref, y)
e = ref(:) - y(:);
mse = mean(e.^2);
snr_db = 10*log10(mean(ref.^2) / (mse + eps));
end
