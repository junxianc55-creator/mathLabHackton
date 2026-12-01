% Reproducible synthetic signals, not historical climate observations.
root=fileparts(mfilename('fullpath')); rng(42);
t=(0:599)';
% Periods 48, 72, 30 months; amplitudes sum to 1 degree C.
clean=0.55*sin(2*pi*t/48)+0.30*sin(2*pi*t/72)+0.15*sin(2*pi*t/30);
noisy=clean+0.3*randn(size(clean));
writetable(table(t,clean,noisy),fullfile(root,'elnino_synthetic.csv'));
fprintf('elnino_synthetic.csv: 600 samples, 1 month, noise SD 0.3 C\n');
clean=45*ones(size(t)); h=t>=120 & t<420; c=t>=420;
clean(h)=85-40*exp(-(t(h)-120)/15);
T420=85-40*exp(-300/15);
clean(c)=45+(T420-45)*exp(-(t(c)-420)/15);
noisy=clean+2*randn(size(clean));
idx=randperm(600,5); noisy(idx)=noisy(idx)+8;
writetable(table(t,clean,noisy),fullfile(root,'chip_synthetic.csv'));
fprintf('chip_synthetic.csv: 600 samples, 1 second, noise SD 2 C, 5 glitches\n');
