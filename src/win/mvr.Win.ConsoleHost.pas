unit mvr.Win.ConsoleHost;

{ The old name of mvr.Core.ConsoleHost, which also runs on Linux. Kept so that existing code compiles; new code uses
  mvr.Core.ConsoleHost. }

interface

uses
  mvr.Core.ConsoleHost;

type
  /// <summary>See mvr.Core.ConsoleHost.</summary>
  TConsoleHost = mvr.Core.ConsoleHost.TConsoleHost;

implementation

end.
