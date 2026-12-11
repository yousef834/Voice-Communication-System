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
%   main.m        run orchestration
%   main_output.m WAV and figure output
%   experiments.m parameter and channel studies
%   voice_lib.m   public settings API
%   voice_processing.m signal-processing implementation
%   dashboard.m   interactive window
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
O = main_output();                         % WAV and figure helpers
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
    O.save_wav(fullfile('results', [names{k} '.wav']), y, P.fs);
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
O.save_figures(x, Y, D, names, P);
sweep = experiments(L, x, ref, names, P);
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
