function [results,summary] = run_lab3_analysis(file,variable,dimOrder,Fs,p)
% 可独立运行的作业入口。维度顺序必须按随数据提供的 readme 设置。
% 示例（仅当原变量维度为 target×通道×样本×trial）：
% p=ssvep_defaults; [R,S]=run_lab3_analysis('subject.mat','eeg',[3 2 4 1],256,p);
if nargin<5, p=ssvep_defaults; end
d=ssvep_load(file,variable,dimOrder,Fs,p.frequencies);
[results,summary]=ssvep_evaluate(d,p);
disp(summary);
end
