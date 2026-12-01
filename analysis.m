root=fileparts(mfilename('fullpath')); out=fullfile(root,'figures');
if ~exist(out,'dir'), mkdir(out); end
names={'elnino','chip'}; N=1:40; A=.02:.02:1; matched=[5 10 15 20 30 40];
blue=[0 .35 .8]; orange=[.9 .4 .1]; overall=[]; equivalent=[];
for d=1:2
 name=names{d}; path=fullfile(root,[name '_synthetic.csv']);
 assert(isfile(path),'Missing dataset: run generateData.m first');
 T=readtable(path); assert(isequal(T.Properties.VariableNames,{'t','clean','noisy'}) && height(T)==600 && all(isfinite(T{:,:}),'all'),'Invalid dataset');
 t=T.t; c=T.clean; x=T.noisy; rm=@(y)sqrt(mean((y-c).^2)); base=rm(x);
 m=arrayfun(@(n)rm(movingAvg(x,n)),N); e=arrayfun(@(a)rm(expMovingAvg(x,a)),A);
 [bm,i]=min(m); [be,j]=min(e); bn=N(i); ba=A(j);
 imp=[NaN NaN]; if base>0, imp=100*(base-[bm be])/base; end
 overall=[overall; d base bn bm imp(1) ba be imp(2)];
 if d==1, timeLabel='Time (months)'; tempLabel='Temperature anomaly (°C)'; else, timeLabel='Time (seconds)'; tempLabel='Temperature (°C)'; end
 f=figure; tiledlayout(1,2);
 nexttile; sweep(N,m,bn,bm,base,'N',blue);
 nexttile; sweep(A,e,ba,be,base,'Alpha',orange);
 sgtitle([name ' RMSE sweep']); saveFig(f,out,[name '_rmse_sweep']);
 f=figure; plot(t,x,'Color',[.75 .75 .75]); hold on; plot(t,c,'k--','LineWidth',1.3);
 plot(t,movingAvg(x,bn),'Color',blue); plot(t,expMovingAvg(x,ba),'Color',orange);
 xlabel(timeLabel); ylabel(tempLabel); title([name ' best filters']); grid on;
 legend('Noisy','Clean',sprintf('MA N=%d RMSE=%.3f',bn,bm),sprintf('EMA alpha=%.2f RMSE=%.3f',ba,be));
 saveFig(f,out,[name '_best_filters']);
 mm=[]; ee=[]; mt=[]; et=[];
 for k=1:numel(matched)
  n=matched(k); a=2/(n+1); ym=movingAvg(x,n); ye=expMovingAvg(x,a);
  mm(k)=rm(ym); ee(k)=rm(ye); mt(k)=NaN; et(k)=NaN;
  if d==2, mt(k)=response(t,ym); et(k)=response(t,ye); end
  equivalent=[equivalent; d n a mm(k) ee(k) mm(k)-ee(k) mt(k) et(k)];
 end
 f=figure; tiledlayout(1,1+(d==2)); nexttile;
 plot(matched,mm,'-o','Color',blue); hold on; plot(matched,ee,'-s','Color',orange); xlabel('N'); ylabel('RMSE (°C)'); legend('MA','Matched EMA'); grid on;
 if d==2
 nexttile; plot(matched,mt,'-o','Color',blue); hold on; plot(matched,et,'-s','Color',orange); xlabel('N'); ylabel('90% response (s)'); legend('MA','Matched EMA'); grid on;
 end
 sgtitle([name ' equivalent filters']); saveFig(f,out,[name '_equivalent_filters']);
 if d==2
  cleanTime=response(t,c); params=[5 15 30 .3 .1 .05]; results=zeros(6,5); ys=zeros(600,6);
  for k=1:6
   if k<=3, y=movingAvg(x,params(k)); type=1; else, y=expMovingAvg(x,params(k)); type=2; end
   ys(:,k)=y; r=response(t,y); results(k,:)=[type params(k) rm(y) r r-cleanTime];
  end
  f=figure; hold on;
  scatter(results(1:3,4),results(1:3,3),60,blue,'o','filled'); scatter(results(4:6,4),results(4:6,3),60,orange,'s','filled');
  for k=1:6
   if k<=3, label=sprintf(' N=%g',params(k)); else, label=sprintf(' alpha=%g',params(k)); end
   if isfinite(results(k,4)), text(results(k,4),results(k,3),label,'VerticalAlignment','bottom'); end
  end
  xline(cleanTime,'k--'); xlabel('90% response time (s)'); ylabel('RMSE (°C)'); title('Chip smoothing and response tradeoff'); legend('MA','EMA','Clean response'); grid on; saveFig(f,out,'chip_rmse_vs_delay');
  f=figure; plot(t,c,'k--','LineWidth',1.5); hold on;
  labels={'Clean'};
  styles={'-','--',':'};
  for k=1:6
   if k<=3, color=blue; label=sprintf('MA N=%g',params(k)); else, color=orange; label=sprintf('EMA alpha=%g',params(k)); end
   plot(t,ys(:,k),'Color',color,'LineStyle',styles{mod(k-1,3)+1}); labels{end+1}=label;
  end
  yline(81,'k:'); labels{end+1}='81 C threshold'; xlim([100 200]); xlabel(timeLabel); ylabel(tempLabel); title('Chip heating response'); legend(labels,'Location','southeast'); grid on; saveFig(f,out,'chip_step_response');
  fprintf('Clean response %.4f s; theoretical %.4f s\n',cleanTime,-15*log(.1));
  disp(array2table(results,'VariableNames',{'FilterType','Parameter','RMSE','ResponseTime','AdditionalDelay'}));
  fprintf('FilterType 1=MA, 2=EMA. NaN means threshold not reached. Negative delay can arise from noise.\n');
  fprintf('MA N=5 to 30: RMSE %.4f to %.4f, response %.4f to %.4f s. EMA alpha=.3 to .05: RMSE %.4f to %.4f, response %.4f to %.4f s.\n',results(1,3),results(3,3),results(1,4),results(3,4),results(4,3),results(6,3),results(4,4),results(6,4));
 end
end
disp(array2table(overall,'VariableNames',{'Dataset','Baseline','BestN','MA_RMSE','MA_ImprovementPct','BestAlpha','EMA_RMSE','EMA_ImprovementPct'}));
disp(array2table(equivalent,'VariableNames',{'Dataset','N','Alpha','MA_RMSE','EMA_RMSE','Difference','MA_Response','EMA_Response'}));
fprintf('Dataset 1=El Nino, 2=Chip. Matching alpha=2/(N+1) matches steady-state white noise suppression and low-frequency delay, not transient behavior.\n');
function sweep(p,v,best,minimum,base,label,color)
plot(p,v,'Color',color); hold on; plot(best,minimum,'ko','MarkerFaceColor','k'); yline(base,'--'); xlabel(label); ylabel('RMSE (°C)'); title(sprintf('Best %s=%g',label,best)); legend('RMSE','Minimum','Noisy baseline'); grid on;
end
function r=response(t,y)
i=find(t>=120 & t<420 & y>=81,1); r=NaN;
if isempty(i), return; end
if t(i)==120, r=0; else, r=t(i-1)+(81-y(i-1))/(y(i)-y(i-1))*(t(i)-t(i-1))-120; end
end
function saveFig(f,out,name)
set(f,'Color','w','Position',[100 100 1100 550]); exportgraphics(f,fullfile(out,[name '.png']),'Resolution',300);
end
