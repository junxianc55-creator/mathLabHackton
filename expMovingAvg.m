% =========================================================================
% TEMPORARY PLACEHOLDER — replace with Teammate A's implementation.
% =========================================================================
% Created by Teammate B only so filterApp.m can be built and demonstrated
% before Teammate A's file is ready. It follows the shared contract exactly.
% Replace this whole file with Teammate A's expMovingAvg.m -- filterApp.m
% does not need any change.
% =========================================================================
function y = expMovingAvg(x, alpha)
%EXPMOVINGAVG  Exponential moving average (first-order recursive smoother).
%   y = expMovingAvg(x, alpha) returns a column vector, the same length as
%   x, with
%
%       y(1) = x(1)
%       y(n) = alpha*x(n) + (1-alpha)*y(n-1),    0 < alpha <= 1
%
%   Large alpha follows the input closely; small alpha smooths more but
%   reacts more slowly. alpha = 1 returns x unchanged.
%
%   TEMPORARY PLACEHOLDER — replace with Teammate A's implementation.

    validateattributes(alpha, {'numeric'}, {'scalar', 'real', '>', 0, '<=', 1}, mfilename, 'alpha', 2);

    x = double(x(:));                       % work with a column vector
    y = x;                                  % y(1) = x(1) exactly (also handles numel(x) <= 1)
    if numel(x) > 1
        % filter(b, a, ...) computes y(n) = alpha*x(n) - (alpha-1)*y(n-1)
        %                                 = alpha*x(n) + (1-alpha)*y(n-1).
        % It runs on samples 2..end. The initial condition zi = (1-alpha)*x(1)
        % feeds in y(1) = x(1), so y(2) = alpha*x(2) + (1-alpha)*x(1).
        % (Running filter on all of x would compute y(1) as
        %  alpha*x(1) + (1-alpha)*x(1), which can differ from x(1) by
        %  floating-point rounding.)
        y(2:end) = filter(alpha, [1, alpha - 1], x(2:end), (1 - alpha) * x(1));
    end
end
