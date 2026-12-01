function y = expMovingAvg(x,alpha)
% Recursive average: smaller alpha smooths more and responds slower.
% Only the preceding output is needed, not an entire window.
validateattributes(x,{'numeric'},{'column','nonempty','real','finite'});
validateattributes(alpha,{'numeric'},{'scalar','real','finite','>',0,'<=',1});
x=double(x); alpha=double(alpha); y=zeros(size(x));
y(1)=x(1);
for n=2:numel(x)
    y(n)=alpha*x(n)+(1-alpha)*y(n-1);
end
end
