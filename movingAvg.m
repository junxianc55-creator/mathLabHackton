function y = movingAvg(x,N)
% Causal trailing average; startup uses available samples only.
validateattributes(x,{'numeric'},{'column','nonempty','real','finite'});
validateattributes(N,{'numeric'},{'scalar','real','finite','integer','positive'});
x=double(x); N=double(N); y=zeros(size(x));
for n=1:numel(x)
    first=max(1,n-N+1);
    s=0;
    for k=first:n
        s=s+x(k);
    end
    y(n)=s/(n-first+1);
end
end
