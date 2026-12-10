function [results,summary] = ssvep_evaluate(d,p,progress)
% 在带target/trial标签的数据上比较三种SSVEP方法。
% 输入 d：ssvep_load输出；p：参数；progress：可选进度回调，接收0到1。
% 输出 results：逐次预测、真值、正确性与耗时；summary：三方法汇总。
% 单通道多trial FFT每类作一次决策；八通道FFT/CCA使用相同单trial窗口。
% 所有方法共用预处理；跨trial/通道平均幅度谱，不直接平均原始波形。
% 多trial方法使用更多数据，准确率比较必须同时报告每次决策的数据秒数。
if nargin<3, progress=@(~) []; end
if ~d.isDataset, error('三组评价需要带有 target/trial 维的公开数据。'); end
data = d.data; p.frequencies = d.frequencies;
if size(data,2)<8, error('本次作业的多通道实验需要 8 通道。'); end
if p.channel<1 || p.channel>size(data,2), error('单通道编号超出范围。'); end
K = size(data,4); T = size(data,3);
if p.allTrials, trials=1:T; else, trials=p.trial; end
if any(trials<1 | trials>T), error('trial 编号超出范围。'); end
method=strings(0,1); target=[]; trial=[]; predicted=[]; seconds=[]; cost=[];
for k=1:K
    timer=tic; spectra=[];
    for j=1:T
        X=ssvep_preprocess(data(:,p.channel,j,k),d.Fs,p);
        [a,f]=ssvep_spectrum(X,d.Fs);
        spectra(:,j)=a; %#ok<AGROW>
    end
    % 方法1：同一类别的全部trial平均幅度谱，每类作一次决策。
    pred=ssvep_fft(mean(spectra,2),f,p);
    append("FFT 单通道多trial",k,0,pred,toc(timer),T*p.seconds);
    % 方法2/3：相同八通道、同一trial、同一预处理分析段。
    for j=trials
        timer=tic;
        X=ssvep_preprocess(data(:,1:8,j,k),d.Fs,p);
        prepTime=toc(timer);
        timer=tic; [a,f]=ssvep_spectrum(X,d.Fs);
        pred=ssvep_fft(mean(a,2),f,p);
        append("FFT 8通道单trial",k,j,pred,prepTime+toc(timer),p.seconds);
        timer=tic; pred=ssvep_cca(X,d.Fs,p);
        append("CCA 8通道单trial",k,j,pred,prepTime+toc(timer),p.seconds);
    end
    progress(k/K);
end
% 真实类别仅用于分组和最后评分，不输入FFT或CCA分类器。
trueHz=p.frequencies(target).'; predHz=p.frequencies(predicted).';
results=table(method,target,trial,predicted,trueHz,predHz,target==predicted,seconds,cost, ...
    'VariableNames',{'Method','TrueClass','Trial','PredictedClass','TrueHz','PredictedHz','Correct','DataSeconds','ComputeSeconds'});
names=unique(method,'stable'); count=zeros(3,1); accuracy=count; elapsed=count; duration=count;
for k=1:numel(names)
    rows=method==names(k); count(k)=sum(rows);
    accuracy(k)=100*mean(results.Correct(rows));
    elapsed(k)=mean(cost(rows)); duration(k)=mean(seconds(rows));
end
summary=table(names,count,accuracy,elapsed,duration,'VariableNames', ...
    {'Method','Decisions','AccuracyPercent','MeanComputeSeconds','DataSecondsPerDecision'});
    function append(m,k,j,pred,elapsed,duration)
        method(end+1,1)=m; target(end+1,1)=k; trial(end+1,1)=j;
        predicted(end+1,1)=pred; cost(end+1,1)=elapsed; seconds(end+1,1)=duration;
    end
end
