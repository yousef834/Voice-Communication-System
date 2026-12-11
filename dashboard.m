function dashboard(L, x, ref, P, rate, snr_clean, sweep)
% DASHBOARD  the interactive window. Pick a method, drag the channel-SNR
% slider, and every stage (message -> sent -> received -> recovered) is
% recomputed and redrawn live. No toolbox needed (MATLAB or Octave).
%
% Inputs (all prepared by main.m):
%   L         box of functions from voice_lib (run_link, metrics, ...)
%   x         input voice                    ref   reference (3.4 kHz limited)
%   P         settings                       rate  bit rate of each method
%   snr_clean output SNR with a perfect channel, one value per method
%   sweep     quality-vs-noise curves (sweep.snr, sweep.S)
%
% Names: GUI = Graphical User Interface, SNR = signal-to-noise ratio,
%        MSE = mean squared error, BER = bit error rate,
%        "fig" = the window, "h" = handles (links) to the plots and labels.
%
% How the code is organised: a small struct "st" (state) is stored inside
% the window with setappdata. Every button/slider callback reads it, changes
% something, and calls redraw().

names = P.methods;
bg = [0.95 0.95 0.97];                     % window background colour

% ---- state stored inside the window ----
st.L = L;  st.x = x;  st.ref = ref;  st.P = P;  st.names = names;
st.rate = rate;  st.snr_clean = snr_clean;  st.sweep = sweep;
st.y = x;                                  % last recovered voice (for Play)

fig = figure('Name', 'Voice Communication Dashboard', 'NumberTitle', 'off', ...
             'Position', [40 40 1320 780], 'Color', bg);
setappdata(fig, 'sel', 1);                 % selected method (1 = PAM)
setappdata(fig, 'snr', P.snr_db);          % current channel SNR

% ---- top row of controls ----
c = {'parent', fig, 'BackgroundColor', bg};     % common options
uicontrol(c{:}, 'Style', 'text', 'String', 'Method:', ...
          'Position', [15 741 50 20], 'HorizontalAlignment', 'left');
uicontrol(c{:}, 'Style', 'popup', 'String', names, ...
          'Position', [68 738 100 25], 'Callback', {@on_method, fig});
uicontrol(c{:}, 'Style', 'text', 'String', 'Channel SNR (dB):', ...
          'Position', [185 741 100 20], 'HorizontalAlignment', 'left');
uicontrol(c{:}, 'Style', 'slider', 'Min', -9, 'Max', 30, 'Value', P.snr_db, ...
          'Position', [290 744 250 16], 'Callback', {@on_snr, fig});
h.snr_label = uicontrol(c{:}, 'Style', 'text', ...
          'String', sprintf('%g dB', P.snr_db), ...
          'Position', [545 741 55 20], 'HorizontalAlignment', 'left');
h.run_btn = uicontrol(c{:}, 'Style', 'pushbutton', ...
          'String', sprintf('Run %s', names{1}), ...
          'Position', [612 736 108 27], 'Callback', {@on_run, fig});
uicontrol(c{:}, 'Style', 'pushbutton', 'String', 'Record voice', ...
          'Position', [728 736 108 27], 'Callback', {@on_record, fig});
h.status = uicontrol(c{:}, 'Style', 'text', 'String', 'Ready.', ...
          'Position', [844 741 250 20], 'HorizontalAlignment', 'left', ...
          'FontSize', 9);
uicontrol(c{:}, 'Style', 'pushbutton', 'String', 'Play original', ...
          'Position', [1105 736 95 27], 'Callback', {@on_play, fig, true});
uicontrol(c{:}, 'Style', 'pushbutton', 'String', 'Play output', ...
          'Position', [1205 736 95 27], 'Callback', {@on_play, fig, false});

% ---- left panel: the link, stage by stage (5 plots) ----
pl = uipanel('parent', fig, 'Title', 'Modulation link (selected method)', ...
             'Units', 'pixels', 'Position', [15 12 640 712]);
h.ax_msg = axes('parent', pl, 'Position', [0.09 0.80  0.86 0.145]);
h.ax_tx  = axes('parent', pl, 'Position', [0.09 0.605 0.86 0.145]);
h.ax_rx  = axes('parent', pl, 'Position', [0.09 0.41  0.86 0.145]);
h.ax_rec = axes('parent', pl, 'Position', [0.09 0.215 0.86 0.145]);
h.ax_all = axes('parent', pl, 'Position', [0.09 0.03  0.86 0.145]);

% ---- right panel: spectrum, SNR sweep, numbers ----
pr = uipanel('parent', fig, 'Title', 'Analysis', ...
             'Units', 'pixels', 'Position', [668 12 640 712]);
h.ax_spec  = axes('parent', pr, 'Position', [0.10 0.58 0.84 0.34]);
h.ax_sweep = axes('parent', pr, 'Position', [0.10 0.18 0.84 0.32]);
h.info = uicontrol('parent', pr, 'Style', 'text', ...
          'Position', [8 8 620 78], 'FontName', 'Courier', 'FontSize', 10, ...
          'HorizontalAlignment', 'left', 'BackgroundColor', 'white');

setappdata(fig, 'st', st);
setappdata(fig, 'h', h);
redraw(fig);
end


%% ======================================================================
%% Drawing
%% ======================================================================

function redraw(fig)
% REDRAW  runs the selected method at the current SNR and redraws all plots.
st = getappdata(fig, 'st');   h = getappdata(fig, 'h');
k = getappdata(fig, 'sel');   snr = getappdata(fig, 'snr');
P = st.P;  x = st.x;  fs = P.fs;  nm = st.names{k};

[y, ber, d] = st.L.run_link(nm, x, P, snr);   % run the whole link
[mse, so] = st.L.metrics(st.ref, y);          % so = output SNR
st.y = y;

% the noiseless SNR is computed once per method (NaN = not yet computed)
if isnan(st.snr_clean(k))
    [~, st.snr_clean(k)] = st.L.metrics(st.ref, st.L.run_link(nm, x, P, Inf));
end
setappdata(fig, 'st', st);

% zoom into the loudest part of the voice
[~, c] = max(abs(x));
i0 = min(max(c - 10, 1), numel(x) - 200);
t = (0:numel(x)-1)' / fs;

% stage 1: message samples
idx = i0:i0+19;
axes(h.ax_msg); cla;
stem(t(idx)*1000, x(idx), 'filled');
grid on; title([nm ': message samples']); ylabel('x');

% stage 2: transmitted signal (8 sample periods)
Ns = P.Ns;
j  = (i0-1)*Ns + (1:8*Ns);
tc = (j-1) / (fs*Ns) * 1000;                  % time in ms
axes(h.ax_tx); cla;
plot(tc, d.tx(j)); grid on; ylim([-1.4 1.4]);
title('Transmitted signal (8 sample periods)'); ylabel('s');

% stage 3: received signal (after the noisy channel)
axes(h.ax_rx); cla;
plot(tc, d.rx(j)); grid on;
title(sprintf('Received waveform, channel SNR = %g dB', snr));
ylabel('r'); xlabel('time (ms)');

% stage 4: recovered voice vs original (DM: also the staircase)
axes(h.ax_rec); cla;
idx2 = i0:i0+199;
plot(t(idx2)*1000, x(idx2), t(idx2)*1000, y(idx2), '--'); grid on;
leg = {'original', 'recovered'};
if strcmp(nm, 'DM')
    K = P.dm_osr;  js = (i0-1)*K + (1:60*K);
    hold on; stairs((js-1)/(K*fs)*1000, d.stair(js), 'g');
    leg{end+1} = 'DM staircase';
end
legend(leg{:}); title('Reconstruction'); ylabel('amp'); xlabel('time (ms)');

% whole signal
axes(h.ax_all); cla;
plot(t, x, t, y, '--'); grid on; ylim([-1.2 1.2]);
title('Whole signal: original vs recovered'); xlabel('time (s)');

% spectrum (frequency content) of original and output
axes(h.ax_spec); cla;
n = numel(x);  hz = 1:floor(n/2);  fq = (hz-1)*fs/n;
X = abs(fft(x));  Yf = abs(fft(y));
plot(fq, 20*log10(X(hz) + 1e-3), fq, 20*log10(Yf(hz) + 1e-3));
grid on; ylim([-60 80]);
legend('original', [nm ' output']);
title('Spectrum (dB)'); xlabel('frequency (Hz)');

% quality vs channel noise; red dot = where we are now
axes(h.ax_sweep); cla; hold on;
marks = {'o-', 's-', '^-', 'd-', 'x-'};
for q = 1:numel(st.names)
    plot(st.sweep.snr, st.sweep.S(q,:), marks{q}, 'linewidth', 1.2);
end
plot(snr, so, 'ko', 'MarkerFaceColor', 'r', 'MarkerSize', 9);
grid on; legend([st.names, {'now'}], 'Location', 'northwest');
xlabel('Channel SNR (dB)'); ylabel('Output SNR (dB)');
title('Voice quality vs channel noise (red dot = current)');
hold off;

% numbers
if isfinite(ber), bs = sprintf('%.2e', ber); else, bs = 'n/a (analog)'; end
if isfinite(st.rate(k)), rs = sprintf('%g kbit/s', st.rate(k)/1000);
else, rs = 'analog'; end
set(h.info, 'String', sprintf(['MSE = %.3e   Output SNR = %.2f dB\n' ...
    'Noiseless output SNR = %.2f dB   BER = %s\n' ...
    'Bit rate = %s   Channel SNR = %g dB'], ...
    mse, so, st.snr_clean(k), bs, rs, snr));
drawnow;
end

function set_status(fig, text)
% SET_STATUS  shows a short message in the status label.
h = getappdata(fig, 'h');
if ishandle(h.status), set(h.status, 'String', text); end
end


%% ======================================================================
%% Callbacks = functions that run when the user clicks or drags
%% ======================================================================

function on_method(src, ~, fig)
% user picked another method in the drop-down list
st = getappdata(fig, 'st');  h = getappdata(fig, 'h');
k = round(get(src, 'Value'));
setappdata(fig, 'sel', k);
set(h.run_btn, 'String', sprintf('Run %s', st.names{k}));
redraw(fig);
end

function on_snr(src, ~, fig)
% user moved the SNR slider
h = getappdata(fig, 'h');
v = get(src, 'Value');
setappdata(fig, 'snr', v);
set(h.snr_label, 'String', sprintf('%g dB', v));
redraw(fig);
end

function on_run(~, ~, fig)
% "Run" button: run the selected method again and save its WAV file
st = getappdata(fig, 'st');
k = getappdata(fig, 'sel');  snr = getappdata(fig, 'snr');
set_status(fig, sprintf('Running %s...', st.names{k}));
drawnow;
redraw(fig);
st = getappdata(fig, 'st');                   % redraw updated st.y
y = st.y;  y(~isfinite(y)) = 0;
try
    audiowrite(fullfile('results', [st.names{k} '.wav']), ...
               y / max(1, max(abs(y))/0.99), st.P.fs);
catch
end
set_status(fig, sprintf('%s done at %g dB.', st.names{k}, snr));
end

function on_record(~, ~, fig)
% "Record voice" button: record 7 s from the microphone, load it as the new
% input signal and redraw.
st = getappdata(fig, 'st');
set_status(fig, 'Recording 7 s - speak now...');
drawnow;
try
    st.L.record_voice();                      % saves voice.wav
catch err
    set_status(fig, sprintf('Recording failed: %s', err.message));
    return;
end
[x, src] = st.L.prepare_signal('voice.wav', st.P.fs);
st.x = x;
st.ref = st.L.lowpass_fir(x, 3400, st.P.fs);
st.snr_clean(:) = NaN;                        % must be recomputed for new voice
setappdata(fig, 'st', st);
redraw(fig);
set_status(fig, sprintf('Recorded %.1f s (%s).', numel(x)/st.P.fs, src));
end

function on_play(~, ~, fig, play_original)
% "Play" buttons: play the original voice or the recovered output
st = getappdata(fig, 'st');
try
    if play_original
        sound(st.x, st.P.fs);
    else
        y = st.y;  y(~isfinite(y)) = 0;
        sound(y / max(1, max(abs(y))), st.P.fs);
    end
catch err
    fprintf('Audio playback skipped: %s\n', err.message);
end
end
