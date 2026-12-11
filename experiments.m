function sweep = experiments(L, x, ref, names, P)
% EXPERIMENTS  runs channel sweeps and PCM/DM parameter studies.
n = numel(names);
snr = -9:3:30;
S = zeros(n, numel(snr));
B = nan(n, numel(snr));
for k = 1:n
    for i = 1:numel(snr)
        [y, B(k,i)] = L.run_link(names{k}, x, P, snr(i));
        [~, S(k,i)] = L.metrics(ref, y);
    end
end

marks = {'o-', 's-', '^-', 'd-', 'x-'};
f = figure('Visible', 'off', 'Position', [0 0 900 550], 'Color', 'w'); hold on
for k = 1:n, plot(snr, S(k,:), marks{k}, 'linewidth', 1.5); end
grid on; legend(names, 'Location', 'northwest');
xlabel('Channel SNR (dB)'); ylabel('Output SNR (dB)');
title('Recovered voice quality vs channel noise');
print(f, fullfile('results', 'fig_snr_sweep.png'), '-dpng', '-r110'); close(f);

s2 = -12:0.5:6;
Tb = [P.Ns/P.nbits, P.Ns/P.dm_osr];
th1 = 0.5*erfc(sqrt(Tb(1))*10.^(s2/20)/sqrt(2));
th2 = 0.5*erfc(sqrt(Tb(2))*10.^(s2/20)/sqrt(2));
b4 = B(4,:); b4(b4 == 0) = NaN;
b5 = B(5,:); b5(b5 == 0) = NaN;
f = figure('Visible', 'off', 'Position', [0 0 900 550], 'Color', 'w');
semilogy(s2, th1, '-', s2, th2, '--', snr, b4, 'o', snr, b5, 'x');
axis([-12 6 1e-6 1]); grid on
legend('PCM theory', 'DM theory', 'PCM simulated', 'DM simulated', ...
       'Location', 'southwest');
xlabel('Channel SNR (dB)'); ylabel('BER'); title('Bit error rate');
print(f, fullfile('results', 'fig_ber.png'), '-dpng', '-r110'); close(f);

fid = fopen(fullfile('results', 'studies.csv'), 'w');
fprintf(fid, 'channel_snr_db,%s,%s,%s,%s,%s,ber_pcm,ber_dm\n', names{:});
for i = 1:numel(snr)
    fprintf(fid, '%g,%.2f,%.2f,%.2f,%.2f,%.2f,%.3e,%.3e\n', snr(i), S(:,i), ...
            B(4,i), B(5,i));
end

fprintf(fid, '\npcm_bits,bit_rate_bps,noiseless_snr_db\n');
for nb = [2 4 8]
    Q = P; Q.nbits = nb;
    [~, v] = L.metrics(ref, L.run_link('PCM', x, Q, Inf));
    fprintf(fid, '%d,%d,%.2f\n', nb, nb*P.fs, v);
end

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
sweep.S = S;
end
