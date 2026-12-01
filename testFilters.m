rng(42); tol=1e-10; errors=[]; passed=[];
signals={7,ones(80,1),[1;zeros(79,1)],[zeros(40,1);ones(40,1)],randn(80,1),-abs(randn(80,1))};
for j=1:numel(signals)
 x=signals{j};
 for N=[1 2 5 10 20 40 50 100]
  y=movingAvg(x,N); r=movmean(x,[N-1 0]);
  e=max(abs(y-r)); errors(end+1)=e; passed(end+1)=e<tol && isequal(size(y),size(x));
  fprintf('MA case %d N=%d error %.3g PASS=%d\n',j,N,e,passed(end));
 end
 for a=[.01 .02 .05 .1 .3 .5 .8 1]
  y=expMovingAvg(x,a); r=filter(a,[1 a-1],x,(1-a)*x(1));
  e=max(abs(y-r)); errors(end+1)=e; passed(end+1)=e<tol && isequal(size(y),size(x));
  fprintf('EMA case %d alpha=%g error %.3g PASS=%d\n',j,a,e,passed(end));
 end
end
bad={[],[1 NaN]',[1 Inf]',[1 2],1i};
for j=1:numel(bad)
 passed(end+1)=rejects(@()movingAvg(bad{j},2));
 passed(end+1)=rejects(@()expMovingAvg(bad{j},.5));
end
for n={0,-1,1.5,Inf,NaN,[1 2]}
 passed(end+1)=rejects(@()movingAvg(1,n{1}));
end
for a={0,-1,1.1,Inf,NaN,[.1 .2]}
 passed(end+1)=rejects(@()expMovingAvg(1,a{1}));
end
fprintf('Total %d; passed %d; failed %d; max error %.3g\n',numel(passed),sum(passed),sum(~passed),max(errors));
assert(all(passed),'Filter verification failed');
function ok=rejects(f)
try
 f(); ok=false;
catch ME
 ok=~isempty(ME.message); fprintf('Expected error: %s\n',ME.message);
end
end
