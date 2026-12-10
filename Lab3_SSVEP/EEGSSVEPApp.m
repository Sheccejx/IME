classdef EEGSSVEPApp < matlab.apps.AppBase
    % Lab3 EEG采集、离线SSVEP识别与三方法评价界面。
    % 启动：EEGSSVEPApp；算法由同目录下的 ssvep_* 函数完成。
    % D.data统一为样本×通道×trial×target；显示操作不修改原始数据。
    properties (Access=public)
        UIFigure
        U=struct()
        P
        D=[]
        Results=table()
        Summary=table()
        AllData=[]
        Fs=250
        Running=false
        SettingsFigure=[]
        ResultsFigure=[]
        FilterFigure=[]
        LastAnalysis=[]
        SelectedDirection=''
        DirectionMarkers=table()
        AcquireTic=[]
        LastMarkerClick=struct('dir','','t',-Inf)
    end
    methods
        function app=EEGSSVEPApp()
            app.P=ssvep_defaults();
            app.createUI();
            registerApp(app,app.UIFigure);
            if nargout==0, clear app; end
        end
        function delete(app)
            app.Running=false;
            figs=[app.SettingsFigure app.ResultsFigure app.FilterFigure];
            for f=figs, if isgraphics(f), delete(f); end, end
            if isgraphics(app.UIFigure), delete(app.UIFigure); end
        end
        function createUI(app)
            % 创建采集、分析及绘图区；回调统一交给guard处理运行异常。
            app.UIFigure=uifigure('Name','Lab3 · EEG / SSVEP','Position',[80 80 1220 780]);
            app.UIFigure.CloseRequestFcn=@(~,~)app.closeApp();
            g=uigridlayout(app.UIFigure,[5 1]);
            g.RowHeight={46,100,42,'1x',30}; g.Padding=[12 10 12 10];
            top=uigridlayout(g,[1 7]); top.ColumnWidth={140,140,140,140,140,'1x',120};
            uibutton(top,'Text','导入 MAT','ButtonPushedFcn',@(~,~)app.guard(@()app.importDialog()));
            uibutton(top,'Text','分析当前数据','ButtonPushedFcn',@(~,~)app.guard(@()app.analyze()));
            uibutton(top,'Text','三种方法批量评价','ButtonPushedFcn',@(~,~)app.guard(@()app.evaluate()));
            uibutton(top,'Text','参数设置…','ButtonPushedFcn',@(~,~)app.settings());
            uibutton(top,'Text','滤波效果检查…','ButtonPushedFcn',@(~,~)app.guard(@()app.inspectFilter()));
            app.U.rawDC=uicheckbox(top,'Text','保留原始直流','Value',false, ...
                'ValueChangedFcn',@(~,~)app.refreshDisplay());
            uibutton(top,'Text','保存 / 导出','ButtonPushedFcn',@(~,~)app.guard(@()app.exportData()));
            controls=uigridlayout(g,[2 10]);
            controls.ColumnWidth={65,110,80,90,100,90,90,90,90,'1x'};
            uilabel(controls,'Text','COM端口');
            app.U.port=uieditfield(controls,'text','Value','COM19');
            uilabel(controls,'Text','采集时长(s)');
            app.U.duration=uieditfield(controls,'numeric','Value',15,'Limits',[1 Inf]);
            app.U.board=uidropdown(controls,'Items',{'Cyton','虚拟板'},'Value','Cyton');
            app.U.start=uibutton(controls,'Text','开始采集','Interruptible','on', ...
                'ButtonPushedFcn',@(~,~)app.guard(@()app.acquire()));
            app.U.stop=uibutton(controls,'Text','停止','Enable','off','ButtonPushedFcn',@(~,~)app.stop());
            uilabel(controls,'Text','方法');
            app.U.method=uidropdown(controls,'Items',{'CCA','FFT'},'Value','CCA');
            app.U.answer=uilabel(controls,'Text','识别结果：—','FontWeight','bold');
            uilabel(controls,'Text','分析通道');
            app.U.channels=uieditfield(controls,'text','Value','1 2 3 4 5 6 7 8');
            uilabel(controls,'Text','Target');
            app.U.target=uispinner(controls,'Value',1,'Limits',[1 12],'Step',1,'RoundFractionalValues','on');
            uilabel(controls,'Text','Trial');
            app.U.trial=uispinner(controls,'Value',1,'Limits',[1 15],'Step',1,'RoundFractionalValues','on');
            app.U.db=uicheckbox(controls,'Text','频谱 dB','Value',false);
            app.U.info=uilabel(controls,'Text','尚未导入数据');
            app.U.info.Layout.Column=[8 10];
            dirBar=uigridlayout(g,[1 6]);
            dirBar.ColumnWidth={75,115,115,115,115,'1x'}; dirBar.Padding=[0 2 0 2];
            uilabel(dirBar,'Text','方向打标');
            app.U.dirButtons=gobjects(1,4);
            for k=1:4
                app.U.dirButtons(k)=uibutton(dirBar,'Text',app.P.directionLabels{k}, ...
                    'ButtonPushedFcn',@(~,~)app.guard(@()app.selectDirection(k)));
            end
            app.U.dirStatus=uilabel(dirBar,'Text','当前方向：未选择（采集前请先点击上/下/左/右）','FontWeight','bold');
            app.updateDirectionUI();
            plots=uigridlayout(g,[2 2]); plots.RowHeight={'1x','1x'};
            app.U.raw=uiaxes(plots); title(app.U.raw,'原始 EEG');
            app.U.filtered=uiaxes(plots); title(app.U.filtered,'滤波后的分析段');
            app.U.fft=uiaxes(plots); title(app.U.fft,'单边幅度谱');
            app.U.score=uiaxes(plots); title(app.U.score,'候选频率得分');
            app.U.status=uilabel(g,'Text','就绪：导入老师数据，或开始在线采集。');
        end
        function guard(app,action)
            % 执行界面操作并显示错误，保留窗口以便修正参数后重试。
            try
                action();
            catch ME
                if isgraphics(app.UIFigure)
                    app.U.status.Text=ME.message;
                    uialert(app.UIFigure,ME.message,'运行提示');
                end
            end
        end
        function closeApp(app)
            % 采集中先通知循环停止，待板卡释放后再关闭界面。
            if app.Running
                app.Running=false;
                app.U.status.Text='正在停止并释放板卡…';
                app.UIFigure.UserData='close';
            else
                delete(app);
            end
        end
        function stop(app)
            app.Running=false;
        end
        function ensureDirectionDefaults(app)
            % 兼容旧版导出文件中的 parameters，补齐方向打标默认映射。
            def=ssvep_defaults();
            if ~isfield(app.P,'directionLabels') || numel(app.P.directionLabels)~=4
                app.P.directionLabels=def.directionLabels;
            end
            if ~isfield(app.P,'directionFreqs') || numel(app.P.directionFreqs)~=4
                app.P.directionFreqs=def.directionFreqs;
            end
        end
        function updateDirectionUI(app)
            % 刷新方向按钮文字、高亮状态及当前选中方向提示。
            if ~isfield(app.U,'dirButtons') || ~all(isgraphics(app.U.dirButtons)), return; end
            app.ensureDirectionDefaults();
            for k=1:4
                lbl=app.P.directionLabels{k};
                fq=app.P.directionFreqs(k);
                btn=app.U.dirButtons(k);
                btn.Text=sprintf('%s (%g Hz)',lbl,fq);
                if strcmp(app.SelectedDirection,lbl)
                    btn.BackgroundColor=[0.20 0.55 0.88];
                    btn.FontColor=[1 1 1];
                    btn.FontWeight='bold';
                else
                    btn.BackgroundColor=[0.96 0.96 0.96];
                    btn.FontColor=[0 0 0];
                    btn.FontWeight='normal';
                end
            end
            if isempty(app.SelectedDirection)
                app.U.dirStatus.Text='当前方向：未选择（采集前请先点击上/下/左/右）';
            else
                idx=find(strcmp(app.P.directionLabels,app.SelectedDirection),1);
                fq=app.P.directionFreqs(idx);
                n=height(app.DirectionMarkers);
                if app.Running
                    app.U.dirStatus.Text=sprintf('当前方向：%s (%g Hz) · 采集中（已打标 %d 次）',app.SelectedDirection,fq,n);
                elseif n>0
                    app.U.dirStatus.Text=sprintf('当前方向：%s (%g Hz) · 上次采集共打标 %d 次（可保存）',app.SelectedDirection,fq,n);
                else
                    app.U.dirStatus.Text=sprintf('当前方向：%s (%g Hz) · 已设初始方向，可开始采集',app.SelectedDirection,fq);
                end
            end
        end
        function selectDirection(app,idx)
            % 采集前设置初始方向；采集中使用独立 tic 句柄记录点击时间与方向频率。
            app.ensureDirectionDefaults();
            dirName=app.P.directionLabels{idx};
            freqHz=app.P.directionFreqs(idx);
            if app.Running && ~isempty(app.AcquireTic)
                tSec=toc(app.AcquireTic);
                % 0.15s 同按钮防误触去抖，避免鼠标双击重复写入。
                if strcmp(app.LastMarkerClick.dir,dirName) && (tSec-app.LastMarkerClick.t)<0.15
                    return;
                end
                app.SelectedDirection=dirName;
                app.LastMarkerClick=struct('dir',dirName,'t',tSec);
                app.appendDirectionMarker(tSec,dirName,freqHz);
                app.updateDirectionUI();
                app.U.status.Text=sprintf('已打标：%s (%g Hz) @ %.3f s（共 %d 条）', ...
                    dirName,freqHz,tSec,height(app.DirectionMarkers));
            else
                app.SelectedDirection=dirName;
                app.updateDirectionUI();
                app.U.status.Text=sprintf('已选择初始方向：%s (%g Hz)，点击“开始采集”即可计时打标。',dirName,freqHz);
            end
            drawnow limitrate;
        end
        function appendDirectionMarker(app,tSec,dirName,freqHz)
            % 追加一条方向打标记录（时间_秒、方向、频率_Hz）。
            row=table(round(tSec,4),string(dirName),freqHz, ...
                'VariableNames',{'时间_秒','方向','频率_Hz'});
            if isempty(app.DirectionMarkers)
                app.DirectionMarkers=row;
            else
                app.DirectionMarkers=[app.DirectionMarkers; row];
            end
        end
        function writeMarkerCsv(~,csvPath,T)
            % 以带 UTF-8 BOM 的 CSV 格式写出，兼容 Windows Excel 与 MATLAB readtable。
            fid=fopen(csvPath,'w','n','UTF-8');
            if fid==-1, error('无法创建方向打标 CSV 文件：%s',csvPath); end
            cleaner=onCleanup(@()fclose(fid)); %#ok<NASGU>
            fwrite(fid,uint8([239 187 191]),'uint8');
            fprintf(fid,'时间_秒,方向,频率_Hz\r\n');
            for i=1:height(T)
                fprintf(fid,'%.4f,%s,%g\r\n',T.('时间_秒')(i),char(T.('方向')(i)),T.('频率_Hz')(i));
            end
        end
        function importDialog(app)
            % 识别自采格式；公开数据由用户按readme确认维度、采样率和类别顺序。
            if app.Running, error('请先停止采集再导入数据。'); end
            [name,folder]=uigetfile('*.mat','选择公开数据或自采 EEG');
            if isequal(name,0), return; end
            file=fullfile(folder,name); vars=whos('-file',file);
            names={vars.name};
            if any(strcmp(names,'eeg_data')) || any(strcmp(names,'all_data')) || any(strcmp(names,'dataset'))
                app.D=ssvep_load(file,'',[],250,[]);
                if ~app.D.isDataset
                    app.P.onsetSample=1; app.P.latencySeconds=0;
                else
                    app.P.frequencies=app.D.frequencies;
                    app.P.onsetSample=39; app.P.latencySeconds=0.135;
                end
                if any(strcmp(names,'parameters'))
                    s=load(file,'parameters'); app.P=s.parameters; app.ensureDirectionDefaults();
                end
                app.loaded(); return;
            end
            numeric=arrayfun(@(v)numel(v.size)==4 && any(strcmp(v.class, ...
                {'double','single','int16','int32','uint16'})),vars);
            names=names(numeric);
            if isempty(names), error('文件中没有四维数值变量，也没有自采 eeg_data/all_data。'); end
            f=uifigure('Name','导入公开数据 · 按 readme 核对维度','Position',[220 230 650 380],'WindowStyle','modal');
            q=uigridlayout(f,[8 2]); q.ColumnWidth={220,'1x'};
            uilabel(q,'Text','数据变量'); v=uidropdown(q,'Items',names);
            uilabel(q,'Text','原变量尺寸'); dims=uilabel(q,'Text','');
            v.ValueChangedFcn=@(~,~)showDims(); showDims();
            uilabel(q,'Text','采样率 Hz'); fs=uieditfield(q,'numeric','Value',256,'Limits',[1 Inf]);
            uilabel(q,'Text','[样本 通道 trial target]对应维度');
            order=uieditfield(q,'text','Value','3 2 4 1');
            uilabel(q,'Text','target顺序对应的频率 Hz');
            freq=uieditfield(q,'text','Value',num2str(app.P.frequencies));
            note=uilabel(q,'Text','维度默认值只是常见格式示例，须按该数据 readme 核对。','WordWrap','on');
            note.Layout.Column=[1 2];
            hint=uilabel(q,'Text','刺激起点第39点，视觉延迟0.135秒；导入后可在参数窗口调整。','WordWrap','on');
            hint.Layout.Column=[1 2];
            uibutton(q,'Text','取消','ButtonPushedFcn',@(~,~)delete(f));
            uibutton(q,'Text','导入','ButtonPushedFcn',@(~,~)app.guard(@commit));
            function showDims()
                idx=find(strcmp({vars.name},v.Value),1);
                dims.Text=mat2str(vars(idx).size);
            end
            function commit()
                frequencies=sscanf(strrep(freq.Value,',',' '),'%f').';
                dimOrder=sscanf(strrep(order.Value,',',' '),'%f').';
                app.D=ssvep_load(file,v.Value,dimOrder,fs.Value,frequencies);
                app.P.frequencies=frequencies;
                app.P.onsetSample=39; app.P.latencySeconds=0.135;
                delete(f); app.loaded();
            end
        end
        function loaded(app)
            % 切换数据后清空旧结果，并排除恒定通道作为默认分析选择。
            app.AllData=[];
            app.Results=table(); app.Summary=table(); app.LastAnalysis=[];
            app.DirectionMarkers=table(); app.AcquireTic=[]; app.updateDirectionUI();
            for ax=[app.U.raw app.U.filtered app.U.fft app.U.score], cla(ax); end
            app.U.answer.Text='识别结果：—';
            if isgraphics(app.ResultsFigure), delete(app.ResultsFigure); end
            if isgraphics(app.FilterFigure), delete(app.FilterFigure); end
            app.Fs=app.D.Fs;
            app.U.target.Limits=[1 max(2,size(app.D.data,4))]; app.U.target.Value=1;
            app.U.trial.Limits=[1 max(2,size(app.D.data,3))]; app.U.trial.Value=1;
            raw=app.D.data(:,:,1,1);
            first=find(any(raw~=0,2),1);
            if isempty(first), error('记录没有非零EEG样本。'); end
            active=find(max(raw(first:end,:),[],1)-min(raw(first:end,:),[],1)>1e-6);
            selected=active;
            if isfield(app.D,'preferred_channels')
                selected=intersect(app.D.preferred_channels,active,'stable');
                if isempty(selected), selected=active; end
            end
            app.U.channels.Value=num2str(selected);
            app.U.info.Text=sprintf('%g Hz · %d点 × %d通道 × %d trial × %d target', ...
                app.Fs,size(app.D.data,1),size(app.D.data,2),size(app.D.data,3),size(app.D.data,4));
            inactive=setdiff(1:size(raw,2),active);
            app.U.status.Text=sprintf('已导入：%s；默认通道 %s；恒定通道 %s', ...
                app.D.file,mat2str(selected),mat2str(inactive));
            if isgraphics(app.SettingsFigure), delete(app.SettingsFigure); end
        end
        function [raw,p,channels]=current(app)
            % 读取当前target、trial和通道，返回原始数据副本与当前参数。
            if isempty(app.D), error('请先导入或采集数据。'); end
            channels=sscanf(strrep(app.U.channels.Value,',',' '),'%f').';
            if isempty(channels) || any(channels~=fix(channels) | channels<1 | channels>size(app.D.data,2))
                error('请输入有效通道编号，用空格分隔。');
            end
            k=app.U.target.Value; j=app.U.trial.Value;
            if k>size(app.D.data,4) || j>size(app.D.data,3), error('target 或 trial 超出数据范围。'); end
            raw=app.D.data(:,channels,j,k); p=app.P;
        end
        function analyze(app)
            [raw,p,channels]=app.current();
            app.displayAnalysis(raw,app.Fs,p,channels);
        end
        function displayAnalysis(app,raw,Fs,p,channels)
            % 共用一次预处理完成识别和绘图；显示去直流不影响保存数据。
            timer=tic; [X,info]=ssvep_preprocess(raw,Fs,p);
            [A,f]=ssvep_spectrum(X,Fs);
            if strcmp(app.U.method.Value,'CCA')
                [label,scores]=ssvep_cca(X,Fs,p);
            else
                [label,scores]=ssvep_fft(mean(A,2),f,p);
            end
            elapsed=toc(timer);
            valid=info.leadingZeroSamples+1:size(raw,1);
            if app.U.rawDC.Value
                app.plotChannels(app.U.raw,(0:size(raw,1)-1)'/Fs,raw,channels);
                title(app.U.raw,'原始值（含直流和起始占位点）');
            else
                view=raw(valid,:)-mean(raw(valid,:),1);
                app.plotChannels(app.U.raw,(valid-1)'/Fs,view,channels);
                title(app.U.raw,'原始 EEG（仅去直流，未滤波）');
            end
            app.plotChannels(app.U.filtered,info.time,X,channels);
            title(app.U.filtered,sprintf('滤波后有效段 · %g–%g Hz',p.band));
            if app.U.db.Value
                plot(app.U.fft,f,20*log10(max(A,eps))); ylabel(app.U.fft,'dB re 1 µV');
            else
                plot(app.U.fft,f,A); ylabel(app.U.fft,'Amplitude (µV)');
            end
            xlim(app.U.fft,[0 min(Fs/2,max(45,p.band(2)+5))]); xlabel(app.U.fft,'Frequency (Hz)');
            legend(app.U.fft,compose('CH%d',channels),'Location','best');
            bar(app.U.score,scores); app.U.score.XTick=1:numel(scores);
            app.U.score.XTickLabel=compose('%.2f',p.frequencies); app.U.score.XTickLabelRotation=45;
            xlabel(app.U.score,'Candidate frequency (Hz)'); title(app.U.score,[app.U.method.Value ' scores']);
            if isfield(app.P,'directionFreqs') && isequal(p.frequencies,app.P.directionFreqs) && ...
                    isfield(app.P,'directionLabels') && numel(app.P.directionLabels)==numel(p.frequencies)
                app.U.answer.Text=sprintf('%s → %s (%.2f Hz)',app.U.method.Value,app.P.directionLabels{label},p.frequencies(label));
            else
                app.U.answer.Text=sprintf('%s → %.2f Hz',app.U.method.Value,p.frequencies(label));
            end
            app.U.status.Text=sprintf('分析段 %.2f 秒；跳过起始全零点 %d 个；耗时 %.3f 秒。时域各通道叠加，保留真实幅值。',p.seconds,info.leadingZeroSamples,elapsed);
            app.LastAnalysis=struct('method',app.U.method.Value,'predictedClass',label, ...
                'predictedHz',p.frequencies(label),'scores',scores,'parameters',p, ...
                'channels',channels,'Fs',Fs,'sampleIndices',info.indices,'computeSeconds',elapsed);
            drawnow limitrate;
        end
        function refreshDisplay(app)
            % 离线模式下按当前直流显示选项重绘，采集时由采集循环更新。
            if ~app.Running && ~isempty(app.D), app.guard(@()app.analyze()); end
        end
        function plotChannels(~,ax,t,X,channels)
            % X每列对应一个通道；共用µV纵轴，不添加偏移或逐通道归一化。
            % 原始图是否去直流由调用处决定，本函数只负责显示。
            plot(ax,t,X);
            ax.YTickMode='auto'; ax.YTickLabelMode='auto';
            xlabel(ax,'Time (s)'); ylabel(ax,'µV'); ylim(ax,'auto');
            legend(ax,compose('CH%d',channels),'Location','best');
            xlim(ax,[t(1) t(end)]); grid(ax,'on');
        end
        function settings(app)
            % 编辑共用参数；参数变更后清除旧结果，避免结果与参数不一致。
            if isgraphics(app.SettingsFigure), figure(app.SettingsFigure); return; end
            app.ensureDirectionDefaults();
            f=uifigure('Name','SSVEP 参数','Position',[240 110 680 700]); app.SettingsFigure=f;
            q=uigridlayout(f,[15 2]); q.ColumnWidth={280,'1x'};
            names={'候选频率 Hz（顺序即类别顺序）','方向频率 Hz（上 下 左 右）','带通下限 Hz','带通上限 Hz','Butterworth阶数参数', ...
                'CCA谐波数','分析时长 s','前后滤波边缘保留余量 s','刺激起点（1-based采样点）', ...
                '视觉延迟 s','评价：单通道编号','评价：固定trial编号'};
            values={num2str(app.P.frequencies),num2str(app.P.directionFreqs),app.P.band(1),app.P.band(2),app.P.order, ...
                app.P.harmonics,app.P.seconds,app.P.edgeSeconds,app.P.onsetSample, ...
                app.P.latencySeconds,app.P.channel,app.P.trial};
            fields=cell(1,numel(names));
            for k=1:numel(names)
                uilabel(q,'Text',names{k});
                if k<=2, fields{k}=uieditfield(q,'text','Value',values{k});
                else, fields{k}=uieditfield(q,'numeric','Value',values{k}); end
            end
            notch=uicheckbox(q,'Text','50 Hz陷波','Value',app.P.notch);
            allTrials=uicheckbox(q,'Text','遍历全部trial评价FFT/CCA','Value',app.P.allTrials);
            hint=uilabel(q,'Text','自采数据若无刺激事件，应设起点=1、延迟=0；方向频率顺序对应界面上的“上、下、左、右”按钮。','WordWrap','on');
            hint.Layout.Column=[1 2];
            uilabel(q,'Text',''); uibutton(q,'Text','应用参数','ButtonPushedFcn',@(~,~)app.guard(@apply));
            function apply()
                p=app.P; p.frequencies=sscanf(strrep(fields{1}.Value,',',' '),'%f').';
                p.directionFreqs=sscanf(strrep(fields{2}.Value,',',' '),'%f').';
                p.band=[fields{3}.Value fields{4}.Value]; p.order=fields{5}.Value;
                p.harmonics=fields{6}.Value; p.seconds=fields{7}.Value;
                p.edgeSeconds=fields{8}.Value; p.onsetSample=fields{9}.Value;
                p.latencySeconds=fields{10}.Value; p.channel=fields{11}.Value; p.trial=fields{12}.Value;
                p.notch=notch.Value; p.allTrials=allTrials.Value;
                ints=[p.order p.harmonics p.onsetSample p.channel p.trial];
                if isempty(p.frequencies) || any(~isfinite(p.frequencies) | p.frequencies<=0) || ...
                        numel(p.directionFreqs)~=4 || any(~isfinite(p.directionFreqs) | p.directionFreqs<=0) || ...
                        any(ints<1 | ints~=fix(ints)) || p.seconds<=0 || p.edgeSeconds<0 || p.latencySeconds<0
                    error('频率和时长应为正数（方向频率需为4个正数）；阶数、谐波数、起点、通道和trial应为正整数。');
                end
                if ~isempty(app.D) && app.D.isDataset
                    if numel(p.frequencies)~=size(app.D.data,4), error('频率数必须与target数一致。'); end
                    app.D.frequencies=p.frequencies;
                end
                app.P=p; app.Results=table(); app.Summary=table(); app.LastAnalysis=[];
                app.updateDirectionUI();
                app.U.status.Text='参数已应用；原评价结果已清空，请重新分析。'; delete(f);
            end
        end
        function inspectFilter(app)
            % 显示滤波器响应及同一有效段的滤波前后对比，可逐通道检查。
            [raw,p,channels]=app.current(); [X,info]=ssvep_preprocess(raw,app.Fs,p);
            if isgraphics(app.FilterFigure), delete(app.FilterFigure); end
            f=uifigure('Name','滤波效果检查','Position',[120 50 1120 850]); app.FilterFigure=f;
            q=uigridlayout(f,[4 2]); q.RowHeight={45,'1x','1x','1x'};
            bar=uigridlayout(q,[1 3]); bar.Layout.Column=[1 2]; bar.ColumnWidth={70,110,'1x'};
            uilabel(bar,'Text','查看通道');
            menu=uidropdown(bar,'Items',cellstr(compose('CH%d',channels)), ...
                'ItemsData',num2cell(1:numel(channels)),'Value',1);
            uilabel(bar,'Text','波形使用同一有效段；原始段仅去均值。纵轴保留真实 µV，未归一化。','WordWrap','on');
            ax=gobjects(1,6);
            for k=1:6, ax(k)=uiaxes(q); end
            app.U.filterAxes=ax; app.U.filterChannel=menu;
            [h,w]=freqz(info.b,info.a,4096,app.Fs);
            if p.notch
                [bn,an]=butter(2,[49 51]/(app.Fs/2),'stop');
                h=h.*freqz(bn,an,4096,app.Fs);
            end
            plot(ax(1),w,20*log10(max(abs(h).^2,eps)));
            title(ax(1),'滤波器有效幅频响应（不是EEG）'); xlabel(ax(1),'Hz'); ylabel(ax(1),'dB');
            xlim(ax(1),[0 min(80,app.Fs/2)]); ylim(ax(1),[-100 5]); grid(ax(1),'on');
            [h,t]=impz(info.b,info.a,round(app.Fs),app.Fs);
            plot(ax(2),t,h); title(ax(2),'带通单程冲激响应（不是EEG）'); xlabel(ax(2),'s'); grid(ax(2),'on');
            menu.ValueChangedFcn=@(~,~)redraw(); redraw();
            function redraw()
                c=menu.Value; original=info.raw(:,c)-mean(info.raw(:,c));
                plot(ax(3),info.time,original); title(ax(3),sprintf('CH%d 原始段 · 仅去均值',channels(c)));
                plot(ax(4),info.time,X(:,c)); title(ax(4),sprintf('CH%d 滤波后 · %g–%g Hz',channels(c),p.band));
                for j=[3 4], xlabel(ax(j),'Time (s)'); ylabel(ax(j),'µV'); grid(ax(j),'on'); xlim(ax(j),[info.time(1) info.time(end)]); end
                [a,fr]=ssvep_spectrum(original,app.Fs); [b,~]=ssvep_spectrum(X(:,c),app.Fs);
                plot(ax(5),fr,20*log10(max(a,eps)),fr,20*log10(max(b,eps)));
                xlim(ax(5),[0 min(70,app.Fs/2)]); legend(ax(5),{'原始段去均值','滤波后'},'Location','best');
                title(ax(5),'同一段幅度谱对比'); xlabel(ax(5),'Hz'); ylabel(ax(5),'dB re 1 µV'); grid(ax(5),'on');
                valid=info.leadingZeroSamples+1:size(raw,1);
                centered=raw(valid,c)-mean(raw(valid,c));
                plot(ax(6),(valid-1)'/app.Fs,centered);
                xline(ax(6),info.time(1),'--'); xline(ax(6),info.time(end),'--');
                title(ax(6),'整段原始波形 · 虚线之间用于分析'); xlabel(ax(6),'Time (s)'); ylabel(ax(6),'µV'); grid(ax(6),'on');
            end
        end
        function evaluate(app)
            % 按统一参数运行三组实验，并更新评价进度和结果窗口。
            if isempty(app.D), error('请先导入公开数据。'); end
            app.U.status.Text='正在计算三组方法…'; drawnow;
            [app.Results,app.Summary]=ssvep_evaluate(app.D,app.P,@progress);
            app.showResults(); app.U.status.Text='三组方法评价完成，可导出结果和参数。';
            function progress(value)
                app.U.status.Text=sprintf('批量评价 %.0f%%',100*value); drawnow limitrate;
            end
        end
        function showResults(app)
            % 展示逐次预测和汇总，并提示多trial与单trial的数据成本差异。
            if isgraphics(app.ResultsFigure), delete(app.ResultsFigure); end
            f=uifigure('Name','三种方法评价结果','Position',[140 100 1100 720]); app.ResultsFigure=f;
            q=uigridlayout(f,[4 1]); q.RowHeight={130,180,'1x',45};
            uitable(q,'Data',app.Summary);
            ax=uiaxes(q); bar(ax,app.Summary.AccuracyPercent); ylim(ax,[0 100]);
            ax.XTick=1:height(app.Summary); ax.XTickLabel=cellstr(app.Summary.Method); ylabel(ax,'Accuracy (%)');
            uitable(q,'Data',app.Results);
            uilabel(q,'Text','单通道多trial每次决策使用全部trial；另外两种每次只使用一个trial。数据量不同，准确率需结合数据时长比较。','WordWrap','on');
        end
        function acquire(app)
            % 读取BrainFlow缓冲区并滚动分析；正常结束和异常路径均释放板卡。
            if app.Running, return; end
            app.ensureDirectionDefaults();
            if isempty(app.SelectedDirection)
                error('请先点击“上/下/左/右”选择初始方向，再开始采集。');
            end
            params=BrainFlowInputParams(); params.serial_port=app.U.port.Value;
            if strcmp(app.U.board.Value,'Cyton'), id=int32(BoardIds.CYTON_BOARD);
            else, id=int32(BoardIds.SYNTHETIC_BOARD); params.serial_port=''; end
            preset=int32(BrainFlowPresets.DEFAULT_PRESET);
            app.AllData=[];
            board=BoardShim(id,params); prepared=false; streaming=false;
            try
            app.Fs=double(BoardShim.get_sampling_rate(id,preset));
            eegRows=double(BoardShim.get_eeg_channels(id,preset))+1; % BrainFlow返回0-based索引
            app.AllData=[]; app.Results=table(); app.Summary=table(); app.LastAnalysis=[];
            app.Running=true; app.U.start.Enable='off'; app.U.stop.Enable='on';
            board.prepare_session(); prepared=true; board.start_stream(45000,''); streaming=true;
            % 使用独立 tic 句柄计时，避免被 displayAnalysis 内部 tic 覆盖。
            app.AcquireTic=tic; timer=app.AcquireTic; lastUpdate=-Inf;
            app.DirectionMarkers=table();
            initIdx=find(strcmp(app.P.directionLabels,app.SelectedDirection),1);
            app.LastMarkerClick=struct('dir',app.SelectedDirection,'t',0);
            app.appendDirectionMarker(0,app.SelectedDirection,app.P.directionFreqs(initIdx));
            app.updateDirectionUI();
            p=app.P; p.frequencies=app.P.directionFreqs; p.onsetSample=1; p.latencySeconds=0;
            bufferPoints=ceil((p.seconds+2*p.edgeSeconds)*app.Fs)+2;
            while app.Running && toc(timer)<app.U.duration.Value
                pause(0.05); drawnow;
                count=board.get_board_data_count(preset);
                if count>0, app.AllData=[app.AllData board.get_board_data(count,preset)]; end
                if size(app.AllData,2)>=bufferPoints && toc(timer)-lastUpdate>=0.3
                    channels=sscanf(strrep(app.U.channels.Value,',',' '),'%f').';
                    if isempty(channels) || any(channels<1 | channels>numel(eegRows) | channels~=fix(channels))
                        error('分析通道超出板卡EEG通道范围。');
                    end
                    raw=app.AllData(eegRows(channels),end-bufferPoints+1:end).';
                    app.displayAnalysis(raw,app.Fs,p,channels); lastUpdate=toc(timer);
                    app.U.status.Text=sprintf('采集 %.1f / %.1f s；%s',toc(timer),app.U.duration.Value,app.U.answer.Text);
                end
            end
            board.stop_stream(); streaming=false;
            count=board.get_board_data_count(preset);
            if count>0, app.AllData=[app.AllData board.get_board_data(count,preset)]; end
            catch ME
                finish();
                rethrow(ME);
            end
            finish();
            function finish()
                % 只有资源释放使用容错，避免异常覆盖原始报错。
                if streaming, try, board.stop_stream(); catch, end, end
                if prepared, try, board.release_session(); catch, end, end
                app.Running=false;
                app.AcquireTic=[];
                if ~isempty(app.AllData)
                    X=app.AllData(eegRows,:).';
                    app.D=struct('data',reshape(X,size(X,1),size(X,2),1,1), ...
                        'Fs',app.Fs,'frequencies',[],'isDataset',false,'file','实时采集');
                    app.P.onsetSample=1; app.P.latencySeconds=0;
                    app.U.target.Value=1; app.U.trial.Value=1;
                    app.U.info.Text=sprintf('%g Hz · %d通道 · %d点',app.Fs,size(X,2),size(X,1));
                end
                if isgraphics(app.UIFigure)
                    app.U.start.Enable='on'; app.U.stop.Enable='off';
                    app.updateDirectionUI();
                    if isequal(app.UIFigure.UserData,'close'), delete(app); end
                end
            end
        end
        function exportData(app)
            % 保存原始数据、参数和结果；批量评价另导出逐次预测及汇总CSV。
            if isempty(app.D), error('尚无可保存的数据。'); end
            if app.Running, error('请停止采集后保存。'); end
            [name,folder]=uiputfile('*.mat','保存数据、参数和结果','Lab3_SSVEP_results.mat');
            if isequal(name,0), return; end
            dataset=app.D; parameters=app.P; results=app.Results; summary=app.Summary;
            last_analysis=app.LastAnalysis; all_data=app.AllData;
            if isempty(all_data) && isfield(app.D,'all_data'), all_data=app.D.all_data; end
            selected_channels=sscanf(strrep(app.U.channels.Value,',',' '),'%f').';
            Fs=app.D.Fs; t=(0:size(app.D.data,1)-1)/Fs;
            if ~app.D.isDataset
                eeg_data=app.D.data(:,:,1,1).'; channel_numbers=1:size(eeg_data,1);
                direction_markers=app.DirectionMarkers; %#ok<NASGU>
                save(fullfile(folder,name),'dataset','parameters','results','summary','last_analysis', ...
                    'all_data','eeg_data','Fs','t','channel_numbers','selected_channels','direction_markers');
            else
                save(fullfile(folder,name),'dataset','parameters','results','summary','last_analysis','-v7.3');
            end
            [~,stem]=fileparts(name);
            if ~isempty(results)
                writetable(results,fullfile(folder,[stem '_decisions.csv']));
                writetable(summary,fullfile(folder,[stem '_summary.csv']));
            end
            if ~isempty(app.DirectionMarkers)
                markerCsv=fullfile(folder,[stem '.csv']);
                app.writeMarkerCsv(markerCsv,app.DirectionMarkers);
                app.U.status.Text=sprintf('已保存：%s 及同名打标文件 %s',fullfile(folder,name),markerCsv);
            else
                app.U.status.Text=['已保存：' fullfile(folder,name)];
            end
        end
    end
end
