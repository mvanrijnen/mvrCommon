unit mvr.Core.Web;

{ Small helpers for the HTTP front end of a service, independent of the server library. Cross-platform (RTL only).

  Origin: IPTVGateway (IPTV.Api.Server, IPTV.Api.Security) and CoinTrader (CoinTrader.Api.Server).

  - IsJsonTooDeep looks only at brackets outside strings and does not validate the JSON. Call it before
    TJSONObject.ParseJSONValue on a body from outside: that parser is recursive, so thousands of nested arrays
    overflow the stack of the thread and end the process. }

interface

uses
  System.SysUtils;

type
  /// <summary>Helpers for HTTP requests and responses.</summary>
  TWebHelper = class
  public
    const
      cDefaultMaxJsonDepth = 64;
      scUnknownMimeType = 'application/octet-stream';
    /// <summary>The content type for a file name or extension, with charset for text; scUnknownMimeType when
    /// unknown.</summary>
    class function MimeType(const AFileName: string): string; static;
    /// <summary>The token of an "Authorization: Bearer ..." value (scheme without case); '' for anything else.</summary>
    class function BearerToken(const AAuthorization: string): string; static;
    /// <summary>True when arrays and objects in the UTF-8 JSON text are nested deeper than AMaxDepth.</summary>
    class function IsJsonTooDeep(const AJson: TBytes; const AMaxDepth: Integer = cDefaultMaxJsonDepth): Boolean; static;
  end;

implementation

type
  TMimeType = record
    Extension: string;
    ContentType: string;
  end;

const
  scBearer = 'Bearer ';
  cJsonQuote = Ord('"');
  cJsonEscape = Ord('\');
  cMimeTypes: array [0 .. 19] of TMimeType = (
    (Extension: '.html'; ContentType: 'text/html; charset=utf-8'),
    (Extension: '.js'; ContentType: 'text/javascript; charset=utf-8'),
    (Extension: '.mjs'; ContentType: 'text/javascript; charset=utf-8'),
    (Extension: '.css'; ContentType: 'text/css; charset=utf-8'),
    (Extension: '.json'; ContentType: 'application/json; charset=utf-8'),
    (Extension: '.map'; ContentType: 'application/json; charset=utf-8'),
    (Extension: '.webmanifest'; ContentType: 'application/manifest+json; charset=utf-8'),
    (Extension: '.xml'; ContentType: 'application/xml; charset=utf-8'),
    (Extension: '.txt'; ContentType: 'text/plain; charset=utf-8'),
    (Extension: '.md'; ContentType: 'text/markdown; charset=utf-8'),
    (Extension: '.svg'; ContentType: 'image/svg+xml'),
    (Extension: '.png'; ContentType: 'image/png'),
    (Extension: '.jpg'; ContentType: 'image/jpeg'),
    (Extension: '.jpeg'; ContentType: 'image/jpeg'),
    (Extension: '.gif'; ContentType: 'image/gif'),
    (Extension: '.webp'; ContentType: 'image/webp'),
    (Extension: '.ico'; ContentType: 'image/x-icon'),
    (Extension: '.woff'; ContentType: 'font/woff'),
    (Extension: '.woff2'; ContentType: 'font/woff2'),
    (Extension: '.wasm'; ContentType: 'application/wasm'));

class function TWebHelper.MimeType(const AFileName: string): string;
var
  lExtension: string;
  i: Integer;
begin
  Result := scUnknownMimeType;
  lExtension := ExtractFileExt(AFileName);
  for i := Low(cMimeTypes) to High(cMimeTypes) do
  begin
    if SameText(lExtension, cMimeTypes[i].Extension) then
    begin
      Result := cMimeTypes[i].ContentType;
      exit;
    end;
  end;
end;

class function TWebHelper.BearerToken(const AAuthorization: string): string;
var
  lValue: string;
begin
  Result := '';
  lValue := AAuthorization.Trim;
  if lValue.StartsWith(scBearer, True) then
  begin
    Result := lValue.Substring(Length(scBearer)).Trim;
  end;
end;

class function TWebHelper.IsJsonTooDeep(const AJson: TBytes; const AMaxDepth: Integer): Boolean;
var
  lDepth: Integer;
  lIsInString: Boolean;
  lIsEscaped: Boolean;
  lByte: Byte;
begin
  Result := False;
  lDepth := 0;
  lIsInString := False;
  lIsEscaped := False;
  for lByte in AJson do
  begin
    if lIsInString then
    begin
      if lIsEscaped then
      begin
        lIsEscaped := False;
      end
      else if lByte = cJsonEscape then
      begin
        lIsEscaped := True;
      end
      else if lByte = cJsonQuote then
      begin
        lIsInString := False;
      end;
      continue;
    end;
    case lByte of
      cJsonQuote:
        lIsInString := True;
      Ord('['), Ord('{'):
        begin
          Inc(lDepth);
          if lDepth > AMaxDepth then
          begin
            Result := True;
            exit;
          end;
        end;
      Ord(']'), Ord('}'):
        if lDepth > 0 then
        begin
          Dec(lDepth);
        end;
    end;
  end;
end;

end.
