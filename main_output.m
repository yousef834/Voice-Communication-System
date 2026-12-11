function O = main_output()
% MAIN_OUTPUT  WAV and figure helpers used by main.
O.save_wav = @save_wav;
O.save_figures = @save_figures;
end

function save_wav(file, y, fs)
y(~isfinite(y)) = 0;
audiowrite(file, y / max(1, max(abs(y))/0.99), fs);
end

function save_figures(x, Y, D, names, P)
% SAVE_FIGURES  saves the per-method, DM, and all-output figures.
[~, c] = max(abs(x));
i0 = min(max(c - 10, 1), numel(x) - 200);
t = (0:numel(x)-1)' / P.fs;
Ns = P.Ns;

for k = 1:numel(names)
    f = figure('Visible', 'off', 'Position', [0 0 1000 800], 'Color', 'w');
    idx = i0:i0+19;
    subplot(4,1,1); stem(t(idx)*1000, x(idx), 'filled'); grid on
    title([names{k} ': message samples']); ylabel('x');

    j = (i0-1)*Ns + (1:8*Ns);
    tc = (j-1) / (P.fs*Ns) * 1000;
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

f = figure('Visible', 'off', 'Position', [0 0 1000 400], 'Color', 'w');
K = P.dm_osr; j = (i0-1)*K + (1:60*K);
stairs((j-1)/(K*P.fs)*1000, D{5}.stair(j)); hold on
plot(t(i0:i0+59)*1000, x(i0:i0+59), 'r'); grid on
legend('DM staircase', 'message'); xlabel('time (ms)');
print(f, fullfile('results', 'fig_DM_staircase.png'), '-dpng', '-r110'); close(f);

all_y = [{x}, Y]; lab = [{'Original'}, names];
f = figure('Visible', 'off', 'Position', [0 0 1000 1100], 'Color', 'w');
for k = 1:numel(all_y)
    subplot(6,2,2*k-1); plot(t, all_y{k}); ylim([-1.2 1.2]); title(lab{k});
    if k == 6, xlabel('time (s)'); end
    X = abs(fft(all_y{k}));
    h = 1:floor(numel(X)/2);
    subplot(6,2,2*k); plot((h-1)*P.fs/numel(X), 20*log10(X(h) + 1e-3));
    ylim([-60 80]); title([lab{k} ' spectrum (dB)']);
    if k == 6, xlabel('frequency (Hz)'); end
end
print(f, fullfile('results', 'fig_all_outputs.png'), '-dpng', '-r110'); close(f);
end
