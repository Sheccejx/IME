function [X, info] = ssvep_preprocess(raw, Fs, p)
% SSVEP预处理：整段去均值、零相位滤波，再截取分析窗口。
% 输入 raw：样本×通道，单位µV；Fs：Hz；p：ssvep_defaults参数结构。
% 输出 X：分析样本×通道；info：原始索引、时间、同段原始值及滤波器系数。
% 起始连续全零样本按旧记录占位点处理；原始输入与文件均不被修改。
raw = double(raw);
if p.band(1)<=0 || p.band(2)>=Fs/2 || p.band(1)>=p.band(2)
    error('带通范围必须满足 0 < 下限 < 上限 < Fs/2。');
end
if any(~isfinite(raw(:)))
    error('数据包含 NaN 或 Inf，请先处理缺失样本。');
end
% 这些旧录制的第一列是全零占位；在滤波前跳过，原始文件保持不变。
firstValid=find(any(raw~=0,2),1);
if isempty(firstValid), error('没有可分析的非零样本。'); end
skipped=firstValid-1;
raw=raw(firstValid:end,:);
% 带通设计阶数为2*p.order；filtfilt消除相位延迟并使幅频响应平方。
[b,a] = butter(p.order,p.band/(Fs/2));
if size(raw,1)<=3*(max(numel(a),numel(b))-1)
    error('数据太短，无法执行双向滤波。');
end
X = filtfilt(b,a,raw-mean(raw,1));
if p.notch
    if Fs/2<=51, error('50 Hz 陷波要求采样率大于 102 Hz。'); end
    [bn,an] = butter(2,[49 51]/(Fs/2),'stop');
    X = filtfilt(bn,an,X);
end
% 在原始时间轴上定位刺激起点和延迟，并同时保证前后滤波边缘余量。
first = max(1+round(p.edgeSeconds*Fs),p.onsetSample+round(p.latencySeconds*Fs)-skipped);
last = first+round(p.seconds*Fs)-1;
if last>size(X,1)-round(p.edgeSeconds*Fs)
    error('有效数据不足 %.2f 秒；请缩短分析时长或延长记录。',p.seconds);
end
% 将截段索引映射回原始记录，以便绘图、导出和复核。
info.indices = skipped+(first:last);
info.leadingZeroSamples = skipped;
info.time = (info.indices-1)'/Fs;
info.raw = raw(first:last,:);
info.b = b; info.a = a;
X = X(first:last,:);
end

