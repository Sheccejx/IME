function d = ssvep_load(file,variable,dimOrder,Fs,frequencies)
% 导入公开数据或自采MAT，统一为样本×通道×trial×target。
% file：路径；variable：公开数据变量名；空字符表示自动识别自采/导出格式。
% dimOrder：原数组中[样本 通道 trial target]对应的维度编号。
% Fs：采样率Hz（文件有Fs时优先读取）；frequencies：target顺序的频率Hz。
% 输出 d：数据、采样率、频率、来源和isDataset标记；不改写原文件。
% 恢复all_data中的八行仅表示保留原始数据，不代表八个通道均有效。
S = load(file);
if isfield(S,'dataset') && isempty(variable)
    d=S.dataset;
    return;
elseif isfield(S,'eeg_data') && isempty(variable)
    X = double(S.eeg_data).';
    d.preferred_channels=1:size(X,2);
    % 旧版文件 eeg_data 只存了一个通道，但 all_data 仍保留Cyton八通道。
    if size(X,2)==1 && isfield(S,'all_data') && size(S.all_data,1)>=9
        d.preferred_channels=find(all(double(S.all_data(2:9,:))==double(S.eeg_data),2)).';
        X=double(S.all_data(2:9,:)).';
    end
    if isfield(S,'Fs'), Fs=S.Fs; end
    d.data = reshape(X,size(X,1),size(X,2),1,1);
    d.frequencies = []; d.isDataset = false;
elseif isfield(S,'all_data') && isempty(variable)
    X = double(S.all_data(2:9,:)).';
    if isfield(S,'Fs'), Fs=S.Fs; end
    d.data = reshape(X,size(X,1),size(X,2),1,1);
    d.frequencies = []; d.isDataset = false;
else
    if isempty(variable), error('请选择公开数据的四维数值变量。'); end
    X = double(S.(variable));
    if ndims(X)~=4 || ~isequal(sort(dimOrder),1:4)
        error('公开数据应为四维数组，维度顺序必须是 1:4 的排列。');
    end
    d.data = permute(X,dimOrder);
    if size(d.data,4)~=numel(frequencies)
        error('target 维长度与候选频率数量不一致，请核对 readme。');
    end
    d.frequencies = frequencies; d.isDataset = true;
end
if ~isscalar(Fs) || ~isfinite(Fs) || Fs<=0, error('采样率必须为正数。'); end
d.Fs = Fs; d.file = file;
if isfield(S,'all_data'), d.all_data=S.all_data; end
end
