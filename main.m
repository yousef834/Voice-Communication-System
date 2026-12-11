function main()
% MAIN  = the main program. Run it by typing  main  in the Command Window.
%
% What it does, step by step:
%   1. load the voice (voice.wav, or a synthetic test signal)
%   2. send it through 5 systems (PAM, PWM, PPM, PCM, DM) and a noisy channel
%   3. measure quality, print a table, save everything into the "results" folder
%   4. open an interactive dashboard
%   5. play the audio
%
% Files in this project:
%   main.m       (this file) the steps, plus saving figures / CSV tables
%   voice_lib.m  all signal processing: settings, modulators, channel, filter
%   dashboard.m  the interactive window
%
% Names used here:
%   PAM/PWM/PPM/PCM/DM = pulse amplitude / width / position / code /
%                        delta modulation (see the glossary in voice_lib.m)
%   SNR = signal-to-noise ratio     MSE = mean squared error
%   BER = bit error rate            CSV = text table you can open in Excel
%   x = the input voice             y = the recovered voice
%   ref = reference (voice limited to 3.4 kHz, used to measure quality)

%% ---- step 0: setup -------------------------------------------------------
here = fileparts(mfilename('fullpath'));   % folder of this file
if ~isempty(here), cd(here); addpath(here); end

L = voice_lib();                           % the box of functions
P = L.settings();                          % all settings
names = P.methods;
n = numel(names);                          % number of methods (5)

try, rng(1); catch, randn('state', 1); end % same noise every run (repeatable)
if ~exist('results', 'dir'), mkdir('results'); end

%% ---- step 1: input signal ------------------------------------------------
[x, src] = L.prepare_signal('voice.wav', P.fs);
fprintf('Input: %s, %.1f s, fs = %d Hz\n', src, numel(x)/P.fs, P.fs);
ref = L.lowpass_fir(x, 3400, P.fs);        % reference to compare against
audiowrite(fullfile('results', 'original.wav'), 0.99*x, P.fs);

%% ---- step 2: run every method and measure quality -------------------------
rate = [NaN NaN NaN P.fs*P.nbits P.fs*P.dm_osr];   % bit rate (bits/s)
mse = zeros(1, n);  snr_out = zeros(1, n);  snr_clean = zeros(1, n);
ber = nan(1, n);    Y = cell(1, n);         D = cell(1, n);
for k = 1:n
    % (a) with the noisy channel
    [y, ber(k), D{k}] = L.run_link(names{k}, x, P, P.snr_db);
    [mse(k), snr_out(k)] = L.metrics(ref, y);
    % (b) with a perfect channel: shows the quality of the method alone
    y0 = L.run_link(names{k}, x, P, Inf);
    [~, snr_clean(k)] = L.metrics(ref, y0);
    Y{k} = y;
    save_wav(fullfile('results', [names{k} '.wav']), y, P.fs);
end

%% ---- step 3: print and save the results table -----------------------------
fprintf('\nChannel SNR = %g dB\n', P.snr_db);
fprintf('%-6s %12s %14s %14s %10s %10s\n', 'Method', 'MSE', ...
        'SNRout (dB)', 'Noiseless(dB)', 'BER', 'kbit/s');
fid = fopen(fullfile('results', 'metrics.csv'), 'w');
fprintf(fid, 'method,mse,snr_out_db,snr_noiseless_db,ber,bit_rate_bps\n');
for k = 1:n
    fprintf('%-6s %12.3e %14.2f %14.2f %10.2e %10.0f\n', names{k}, ...
            mse(k), snr_out(k), snr_clean(k), ber(k), rate(k)/1000);
    fprintf(fid, '%s,%.4e,%.2f,%.2f,%.4e,%.0f\n', names{k}, mse(k), ...
            snr_out(k), snr_clean(k), ber(k), rate(k));
end
fclose(fid);

%% ---- step 4: figures, experiments, dashboard ------------------------------
save_figures(x, Y, D, names, P);
sweep = run_studies(L, x, ref, names, P);
dashboard(L, x, ref, P, rate, snr_clean, sweep);

%% ---- step 5: play the audio -----------------------------------------------
if P.play
    try
        fprintf('\nPlaying original...\n');
        sound(x, P.fs); pause(numel(x)/P.fs + 0.5);
        for k = 1:n
            fprintf('Playing %s...\n', names{k});
            sound(Y{k} / max(1, max(abs(Y{k}))), P.fs);
            pause(numel(x)/P.fs + 0.5);
        end
    catch err
        fprintf('Audio playback skipped: %s\n', err.message);
    end
end
fprintf('\nDone. See the "results" folder and the dashboard window.\n');
end


%% ======================================================================
%% Helper functions (only used by main)
%% ======================================================================

function save_wav(file, y, fs)
% SAVE_WAV  writes y to a WAV file, scaled so it never clips (|y| <= 0.99).
y(~isfinite(y)) = 0;                       % replace NaN/Inf by silence
audiowrite(file, y / max(1, max(abs(y))/0.99), fs);
end

function save_figures(x, Y, D, names, P)
% SAVE_FIGURES  saves PNG pictures into "results":
%   fig_<method>.png     message samples, sent signal, received signal, output
%   fig_DM_staircase.png the DM staircase following the voice
%   fig_all_outputs.png  whole signals and their spectra
% "Visible off" = draw without opening windows.
[~, c] = max(abs(x));                      % zoom around the loudest point
i0 = min(max(c - 10, 1), numel(x) - 200);
t = (0:numel(x)-1)' / P.fs;
Ns = P.Ns;

for k = 1:numel(names)
    f = figure('Visible', 'off', 'Position', [0 0 1000 800], 'Color', 'w');
    idx = i0:i0+19;                                      % 20 samples
    subplot(4,1,1); stem(t(idx)*1000, x(idx), 'filled'); grid on
    title([names{k} ': message samples']); ylabel('x');

    j  = (i0-1)*Ns + (1:8*Ns);                           % 8 sample periods
    tc = (j-1) / (P.fs*Ns) * 1000;                       % time in ms
    subplot(4,1,2); plot(tc, D{k}.tx(j)); grid on; ylim([-1.4 1.4]);
    title('Transmitted signal (8 sample periods)'); ylabel('s');
    subplot(4,1,3); plot(tc, D{k}.rx(j)); grid on
    title(sprintf('Received signal, channel SNR = %g dB', P.snr_db));
    ylabel('r'); xlabel('time (ms)');

    idx = i0:i0+199;
    subplot(4,1,4);
    plot(t(idx)*1000, x(idx), t(idx)*1000, Y{k}(idx), '--'); grid on
    legend('original', 'recovered'); title('Reconstruction'); xlabel('time (ms)');
    print(f, fullfile('results', ['fig_' names{k} '.png']), '-dpng', '-r110');
    close(f);
end

% DM staircase (DM is the 5th method)
f = figure('Visible', 'off', 'Position', [0 0 1000 400], 'Color', 'w');
K = P.dm_osr; j = (i0-1)*K + (1:60*K);
stairs((j-1)/(K*P.fs)*1000, D{5}.stair(j)); hold on
plot(t(i0:i0+59)*1000, x(i0:i0+59), 'r'); grid on
legend('DM staircase', 'message'); xlabel('time (ms)');
print(f, fullfile('results', 'fig_DM_staircase.png'), '-dpng', '-r110'); close(f);

% all outputs: time signal (left) and spectrum (right)
all_y = [{x}, Y];  lab = [{'Original'}, names];
f = figure('Visible', 'off', 'Position', [0 0 1000 1100], 'Color', 'w');
for k = 1:numel(all_y)
    subplot(6,2,2*k-1); plot(t, all_y{k}); ylim([-1.2 1.2]); title(lab{k});
    if k == 6, xlabel('time (s)'); end
    X = abs(fft(all_y{k}));  h = 1:floor(numel(X)/2);    % first half only
    subplot(6,2,2*k); plot((h-1)*P.fs/numel(X), 20*log10(X(h) + 1e-3));
    ylim([-60 80]); title([lab{k} ' spectrum (dB)']);
    if k == 6, xlabel('frequency (Hz)'); end
end
print(f, fullfile('results', 'fig_all_outputs.png'), '-dpng', '-r110'); close(f);
end

function sweep = run_studies(L, x, ref, names, P)
% RUN_STUDIES  three experiments, saved as PNG + studies.csv:
%   (a) output SNR and BER for different channel SNRs   (the "sweep")
%   (b) PCM with 2, 4, 8 bits per sample
%   (c) DM with different step sizes (small step -> "slope overload",
%       large step -> "granular noise")
% sweep.snr = channel SNRs tested, sweep.S = output SNR of each method.
n = numel(names);
snr = -9:3:30;                                           % channel SNRs (dB)
S = zeros(n, numel(snr));  B = nan(n, numel(snr));
for k = 1:n
    for i = 1:numel(snr)
        [y, B(k,i)] = L.run_link(names{k}, x, P, snr(i));
        [~, S(k,i)] = L.metrics(ref, y);
    end
end

% (a1) quality vs channel noise
marks = {'o-', 's-', '^-', 'd-', 'x-'};
f = figure('Visible', 'off', 'Position', [0 0 900 550], 'Color', 'w'); hold on
for k = 1:n, plot(snr, S(k,:), marks{k}, 'linewidth', 1.5); end
grid on; legend(names, 'Location', 'northwest');
xlabel('Channel SNR (dB)'); ylabel('Output SNR (dB)');
title('Recovered voice quality vs channel noise');
print(f, fullfile('results', 'fig_snr_sweep.png'), '-dpng', '-r110'); close(f);

% (a2) bit error rate: theory vs simulation (theory = 0.5*erfc(...))
s2 = -12:0.5:6;
Tb = [P.Ns/P.nbits, P.Ns/P.dm_osr];                      % samples per bit
th1 = 0.5*erfc(sqrt(Tb(1))*10.^(s2/20)/sqrt(2));         % PCM theory
th2 = 0.5*erfc(sqrt(Tb(2))*10.^(s2/20)/sqrt(2));         % DM theory
b4 = B(4,:); b4(b4 == 0) = NaN;                          % NaN: 0 can't be
b5 = B(5,:); b5(b5 == 0) = NaN;                          % drawn on log axis
f = figure('Visible', 'off', 'Position', [0 0 900 550], 'Color', 'w');
semilogy(s2, th1, '-', s2, th2, '--', snr, b4, 'o', snr, b5, 'x');
axis([-12 6 1e-6 1]); grid on
legend('PCM theory', 'DM theory', 'PCM simulated', 'DM simulated', ...
       'Location', 'southwest');
xlabel('Channel SNR (dB)'); ylabel('BER'); title('Bit error rate');
print(f, fullfile('results', 'fig_ber.png'), '-dpng', '-r110'); close(f);

% studies.csv: sweep table, then PCM bits, then DM steps
fid = fopen(fullfile('results', 'studies.csv'), 'w');
fprintf(fid, 'channel_snr_db,%s,%s,%s,%s,%s,ber_pcm,ber_dm\n', names{:});
for i = 1:numel(snr)
    fprintf(fid, '%g,%.2f,%.2f,%.2f,%.2f,%.2f,%.3e,%.3e\n', snr(i), S(:,i), ...
            B(4,i), B(5,i));
end

% (b) PCM: more bits per sample -> better quality (noiseless channel)
fprintf(fid, '\npcm_bits,bit_rate_bps,noiseless_snr_db\n');
for nb = [2 4 8]
    Q = P; Q.nbits = nb;                                 % change one setting
    [~, v] = L.metrics(ref, L.run_link('PCM', x, Q, Inf));
    fprintf(fid, '%d,%d,%.2f\n', nb, nb*P.fs, v);
end

% (c) DM: effect of the step size (noiseless channel)
steps = [0.01 0.02 0.04 0.06 0.08 0.12 0.16 0.24];
v = zeros(size(steps));
fprintf(fid, '\ndm_step,noiseless_snr_db\n');
for i = 1:numel(steps)
    Q = P; Q.dm_step = steps(i);
    [~, v(i)] = L.metrics(ref, L.run_link('DM', x, Q, Inf));
    fprintf(fid, '%g,%.2f\n', steps(i), v(i));
end
fclose(fid);
f = figure('Visible', 'off', 'Position', [0 0 900 450], 'Color', 'w');
plot(steps, v, 'o-', 'linewidth', 1.5); grid on
xlabel('DM step size'); ylabel('Output SNR (dB), noiseless');
title('Slope overload (small step) vs granular noise (large step)');
print(f, fullfile('results', 'fig_dm_step.png'), '-dpng', '-r110'); close(f);

sweep.snr = snr;
sweep.S   = S;
end
