function [label,scores] = ssvep_fft(A,f,p)
% 按候选基频与二次谐波的幅度和进行FFT识别。
% 输入 A：跨通道或trial平均后的一列幅度谱；f：频率轴；p：参数。
% 输出 label：得分最大的候选索引；scores：按p.frequencies顺序排列的得分。
% 幅度在候选频率处线性插值；同分时取第一个候选，不判定无控制状态。
scores = zeros(1,numel(p.frequencies));
for k = 1:numel(scores)
    fq = p.frequencies(k)*(1:2);
    if any(fq<p.band(1) | fq>p.band(2))
        error('FFT 使用基频与二次谐波，请扩大带通范围以覆盖所有候选频率。');
    end
    scores(k) = sum(interp1(f,A,fq,'linear',0));
end
[~,label] = max(scores);
end
