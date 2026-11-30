% =========================================================================
% TEMPORARY PLACEHOLDER — replace with Teammate A's implementation.
% =========================================================================
% Created by Teammate B only so filterApp.m can be built and demonstrated
% before Teammate A's file is ready. It follows the shared contract exactly.
% Replace this whole file with Teammate A's movingAvg.m -- filterApp.m does
% not need any change.
% =========================================================================
function y = movingAvg(x, N)
%MOVINGAVG  Causal (trailing) N-point moving average.
%   y = movingAvg(x, N) returns a column vector, the same length as x, with
%
%       y(n) = mean( x(max(1, n-N+1) : n) )
%
%   Each output averages the current sample and the N-1 samples before it
%   (no future samples are used, so the filter is causal). For the first
%   N-1 samples only the samples available so far are averaged, so an N
%   larger than numel(x) is allowed.
%
%   TEMPORARY PLACEHOLDER — replace with Teammate A's implementation.

    validateattributes(N, {'numeric'}, {'scalar', 'integer', 'positive'}, mfilename, 'N', 2);

    x = double(x(:));                                  % work with a column vector
    if N == 1
        y = x;                                         % 1-point average = the signal itself (exact)
        return
    end
    y = movmean(x, [N-1 0], 'Endpoints', 'shrink');    % trailing window, partial at the start
end
