function [A,f] = ssvep_spectrum(X,Fs)
% 计算每个通道的Hann窗单边幅度谱。
% 输入 X：样本×通道，单位µV；Fs：采样率Hz。
% 输出 A：频点×通道，单位µV；f：对应频率Hz。
% 用窗函数总和校正相干增益；非直流和非Nyquist分量乘2。
N = size(X,1);
w = hann(N);
nfft = 2^nextpow2(4*N); % 细化取样频点，不改变真实频率分辨能力。
% 去均值后加窗；补零只细化频率采样，不提高真实分辨能力。
Y = fft((X-mean(X,1)).*w,nfft,1);
A = abs(Y(1:nfft/2+1,:))/sum(w);
A(2:end-1,:) = 2*A(2:end-1,:);
f = (0:nfft/2)'*Fs/nfft;
end
