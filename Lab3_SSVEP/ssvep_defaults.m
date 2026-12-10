function p = ssvep_defaults()
% 返回界面和独立分析共用的默认参数结构。
% 频率顺序、采样率与刺激起点须按实际数据readme核对。
% seconds/edgeSeconds/latencySeconds单位为秒；onsetSample为1-based原始采样点。
% order为Butterworth设计阶数参数，带通实际阶数为2*order，双向滤波再平方幅频响应。
p.frequencies = [9.25 11.25 13.25 9.75 11.75 13.75 10.25 12.25 14.25 10.75 12.75 14.75];
p.band = [6 40];
p.order = 4;
p.notch = false;
p.harmonics = 2;
p.seconds = 3;
p.edgeSeconds = 0.15;
p.onsetSample = 39;
p.latencySeconds = 0.135;
p.channel = 1;
p.trial = 1;
p.allTrials = true;
p.method = 'CCA';
% 在线简易方向打标的默认映射（按四频初筛首选组合预设，可在“参数设置…”中修改）。
p.directionLabels = {'上','下','左','右'};
p.directionFreqs = [12 13 14 15.8];
end
