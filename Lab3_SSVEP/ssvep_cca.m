function [label,scores] = ssvep_cca(X,Fs,p)
% 标准CCA识别：取EEG与各候选正余弦参考的最大典型相关系数。
% 输入 X：样本×通道；Fs：Hz；p：候选频率、谐波数及带通等参数。
% 输出 label：最大相关系数的候选索引；scores：各候选的相关系数。
% 用SVD构造中心化数据的列空间正交基，兼容相关或恒定通道。
% 与第一典型相关系数等价，不依赖Statistics and Machine Learning Toolbox。
if max(p.frequencies)*p.harmonics>=Fs/2
    error('最高参考谐波必须小于 Nyquist 频率。');
end
if min(p.frequencies)<p.band(1) || max(p.frequencies)*p.harmonics>p.band(2)
    error('请扩大带通范围，覆盖 CCA 使用的基频及全部参考谐波。');
end
t = (0:size(X,1)-1)'/Fs;
scores = zeros(1,numel(p.frequencies));
X = X-mean(X,1);
Qx = basis(X);
if isempty(Qx), error('分析通道没有变化，无法计算 CCA。'); end
for k = 1:numel(scores)
    Y = zeros(numel(t),2*p.harmonics);
    for h = 1:p.harmonics
        Y(:,2*h-1) = sin(2*pi*h*p.frequencies(k)*t);
        Y(:,2*h) = cos(2*pi*h*p.frequencies(k)*t);
    end
    Qy = basis(Y-mean(Y,1));
    % 两个正交基交叉矩阵的最大奇异值即第一典型相关系数。
    r = svd(Qx'*Qy);
    scores(k) = r(1);
end
[~,label] = max(scores);
end

function Q=basis(X)
[U,S,~]=svd(X,'econ');
s=diag(S);
% 按数值精度保留非零奇异值，避免秩亏导致不稳定。
keep=s>max(size(X))*eps(max(s));
Q=U(:,keep);
end
