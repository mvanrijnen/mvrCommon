unit mvr.Core.Xml;

{ A small XML reader for answers of web services and feeds (RSS, Newznab, NFO files).

  - The whole document becomes a tree of TXmlNode. Names keep their prefix ('newznab:attr'); LocalName is the part after
    it. Namespaces are not resolved.
  - Safe with input from outside: a DOCTYPE is refused, so there are no external and no nested entities, and the depth
    is limited. The caller limits the size.
  - Works the same on every system and needs no COM, unlike Xml.XMLDoc.
  - It accepts more than the standard allows, e.g. an unknown entity stays as it is written. It is no validator. }

interface

uses
  System.Generics.Collections,
  System.SysUtils;

type
  /// <summary>The text is not XML that can be read.</summary>
  EXmlError = class(Exception);

  /// <summary>An element with its attributes, text and children.</summary>
  TXmlNode = class
  private
    FName: string;
    FText: string;
    FAttributes: TArray<TPair<string, string>>;
    FChildren: TObjectList<TXmlNode>;
  public
    constructor Create(const AName: string);
    destructor Destroy; override;
    /// <summary>The value of an attribute; '' when it is missing.</summary>
    function Attribute(const AName: string): string;
    /// <summary>The first child with this full name, or nil.</summary>
    function Find(const AName: string): TXmlNode;
    /// <summary>The trimmed text of the first child with this full name; '' when it is missing.</summary>
    function ChildText(const AName: string): string;
    /// <summary>The name without its prefix.</summary>
    function LocalName: string;
    /// <summary>The name as written, with prefix.</summary>
    property Name: string read FName;
    /// <summary>The text directly in this element, CDATA included.</summary>
    property Text: string read FText;
    property Children: TObjectList<TXmlNode> read FChildren;
  end;

  /// <summary>Reads XML.</summary>
  TXml = class
  public
    const
      cMaxDepth = 64;
    /// <summary>Reads a document and gives its root element, which the caller frees. EXmlError when it is not
    /// readable.</summary>
    class function Parse(const AText: string): TXmlNode; static;
  end;

implementation

uses
  System.Character,
  System.StrUtils,
  mvr.Core.Lang;

const
  cMaxCodePoint = $10FFFF;
  cFirstSurrogate = $D800;
  cLastSurrogate = $DFFF;
  cMaxEntityLength = 10;

resourcestring
  rsBroken = 'Ongeldige XML bij teken %d';
  rsDocType = 'XML met een DOCTYPE wordt geweigerd';
  rsTooDeep = 'De XML is te diep genest';

type
  TXmlParser = class
  private
    FText: string;
    FPos: Integer;
    procedure Fail;
    function Looking(const AText: string): Boolean;
    function TakeUntil(const AEnd: string): string;
    procedure SkipSpace;
    procedure SkipProlog;
    function ReadName: string;
    procedure ReadAttributes(const ANode: TXmlNode);
    function OpenElement(out AIsEmpty: Boolean): TXmlNode;
    procedure CloseElement(const AStack: TStack<TXmlNode>);
    procedure ReadContent(const ARoot: TXmlNode);
    class function Decode(const AText: string): string; static;
    class function TryEntity(const AName: string; out AValue: string): Boolean; static;
  public
    constructor Create(const AText: string);
    function Run: TXmlNode;
  end;

{ TXmlNode }

constructor TXmlNode.Create(const AName: string);
begin
  inherited Create;
  FName := AName;
  FChildren := TObjectList<TXmlNode>.Create;
end;

destructor TXmlNode.Destroy;
begin
  FreeAndNil(FChildren);
  inherited;
end;

function TXmlNode.Attribute(const AName: string): string;
var
  lPair: TPair<string, string>;
begin
  Result := '';
  for lPair in FAttributes do
  begin
    if lPair.Key = AName then
      exit(lPair.Value);
  end;
end;

function TXmlNode.Find(const AName: string): TXmlNode;
begin
  for Result in FChildren do
  begin
    if Result.Name = AName then
      exit;
  end;
  Result := nil;
end;

function TXmlNode.ChildText(const AName: string): string;
var
  lNode: TXmlNode;
begin
  Result := '';
  lNode := Find(AName);
  if lNode <> nil then
  begin
    Result := lNode.Text.Trim;
  end;
end;

function TXmlNode.LocalName: string;
begin
  Result := FName.Substring(FName.IndexOf(':') + 1);
end;

{ TXmlParser }

constructor TXmlParser.Create(const AText: string);
begin
  inherited Create;
  FText := AText;
  FPos := 1;
end;

procedure TXmlParser.Fail;
begin
  raise EXmlError.CreateFmt(_(rsBroken), [FPos]);
end;

function TXmlParser.Looking(const AText: string): Boolean;
var
  i: Integer;
begin
  if FPos + AText.Length - 1 > FText.Length then
    exit(False);
  for i := 1 to AText.Length do
  begin
    if FText[FPos + i - 1] <> AText[i] then
      exit(False);
  end;
  Result := True;
end;

function TXmlParser.TakeUntil(const AEnd: string): string;
var
  lEnd: Integer;
begin
  lEnd := PosEx(AEnd, FText, FPos);
  if lEnd = 0 then
  begin
    Fail;
  end;
  Result := Copy(FText, FPos, lEnd - FPos);
  FPos := lEnd + AEnd.Length;
end;

procedure TXmlParser.SkipSpace;
begin
  while (FPos <= FText.Length) and CharInSet(FText[FPos], [' ', #9, #10, #13]) do
  begin
    Inc(FPos);
  end;
end;

procedure TXmlParser.SkipProlog;
begin
  if Looking(#$FEFF) then
  begin
    Inc(FPos);
  end;
  while True do
  begin
    SkipSpace;
    if Looking('<?') then
    begin
      TakeUntil('?>');
    end
    else if Looking('<!--') then
    begin
      TakeUntil('-->');
    end
    else if Looking('<!') then
    begin
      raise EXmlError.Create(_(rsDocType));
    end
    else
    begin
      exit;
    end;
  end;
end;

function TXmlParser.ReadName: string;
var
  lStart: Integer;
begin
  lStart := FPos;
  while (FPos <= FText.Length) and
    not CharInSet(FText[FPos], [' ', #9, #10, #13, '/', '>', '<', '=', '"', '''', '&', '!', '?']) do
  begin
    Inc(FPos);
  end;
  if FPos = lStart then
  begin
    Fail;
  end;
  Result := Copy(FText, lStart, FPos - lStart);
end;

procedure TXmlParser.ReadAttributes(const ANode: TXmlNode);
var
  lName: string;
  lQuote: Char;
begin
  while True do
  begin
    SkipSpace;
    if (FPos > FText.Length) or CharInSet(FText[FPos], ['/', '>']) then
      exit;
    lName := ReadName;
    SkipSpace;
    if not Looking('=') then
    begin
      Fail;
    end;
    Inc(FPos);
    SkipSpace;
    if not Looking('"') and not Looking('''') then
    begin
      Fail;
    end;
    lQuote := FText[FPos];
    Inc(FPos);
    ANode.FAttributes := ANode.FAttributes + [TPair<string, string>.Create(lName, Decode(TakeUntil(lQuote)))];
  end;
end;

function TXmlParser.OpenElement(out AIsEmpty: Boolean): TXmlNode;
begin
  if not Looking('<') then
  begin
    Fail;
  end;
  Inc(FPos);
  Result := TXmlNode.Create(ReadName);
  try
    ReadAttributes(Result);
    AIsEmpty := Looking('/>');
    if AIsEmpty then
    begin
      Inc(FPos);
    end;
    if not Looking('>') then
    begin
      Fail;
    end;
    Inc(FPos);
  except
    FreeAndNil(Result);
    raise;
  end;
end;

procedure TXmlParser.CloseElement(const AStack: TStack<TXmlNode>);
begin
  Inc(FPos, 2);
  if ReadName <> AStack.Peek.Name then
  begin
    Fail;
  end;
  SkipSpace;
  if not Looking('>') then
  begin
    Fail;
  end;
  Inc(FPos);
  AStack.Pop;
end;

procedure TXmlParser.ReadContent(const ARoot: TXmlNode);
var
  lStack: TStack<TXmlNode>;
  lNode: TXmlNode;
  lNext: Integer;
  lIsEmpty: Boolean;
begin
  // A stack instead of recursion: the depth is limited, whatever the input is.
  lStack := TStack<TXmlNode>.Create;
  try
    lStack.Push(ARoot);
    while lStack.Count > 0 do
    begin
      if Looking('</') then
      begin
        CloseElement(lStack);
      end
      else if Looking('<!--') then
      begin
        TakeUntil('-->');
      end
      else if Looking('<![CDATA[') then
      begin
        Inc(FPos, Length('<![CDATA['));
        lStack.Peek.FText := lStack.Peek.FText + TakeUntil(']]>');
      end
      else if Looking('<?') then
      begin
        TakeUntil('?>');
      end
      else if Looking('<') then
      begin
        if lStack.Count >= TXml.cMaxDepth then
          raise EXmlError.Create(_(rsTooDeep));
        lNode := OpenElement(lIsEmpty);
        lStack.Peek.FChildren.Add(lNode);
        if not lIsEmpty then
        begin
          lStack.Push(lNode);
        end;
      end
      else
      begin
        lNext := PosEx('<', FText, FPos);
        if lNext = 0 then
        begin
          Fail;
        end;
        lStack.Peek.FText := lStack.Peek.FText + Decode(Copy(FText, FPos, lNext - FPos));
        FPos := lNext;
      end;
    end;
  finally
    FreeAndNil(lStack);
  end;
end;

class function TXmlParser.TryEntity(const AName: string; out AValue: string): Boolean;
var
  lCode: Integer;
  lNumber: string;
begin
  Result := True;
  AValue := '';
  if AName = 'amp' then
  begin
    AValue := '&';
  end
  else if AName = 'lt' then
  begin
    AValue := '<';
  end
  else if AName = 'gt' then
  begin
    AValue := '>';
  end
  else if AName = 'quot' then
  begin
    AValue := '"';
  end
  else if AName = 'apos' then
  begin
    AValue := '''';
  end
  else if AName.StartsWith('#') then
  begin
    lNumber := AName.Substring(1);
    if lNumber.StartsWith('x', True) then
    begin
      lNumber := '$' + lNumber.Substring(1);
    end;
    Result := TryStrToInt(lNumber, lCode) and (lCode > 0) and (lCode <= cMaxCodePoint) and
      ((lCode < cFirstSurrogate) or (lCode > cLastSurrogate));
    if Result then
    begin
      AValue := Char.ConvertFromUtf32(lCode);
    end;
  end
  else
  begin
    Result := False;
  end;
end;

class function TXmlParser.Decode(const AText: string): string;
var
  lBuilder: TStringBuilder;
  lPos: Integer;
  lNext: Integer;
  lEnd: Integer;
  lValue: string;
begin
  lNext := Pos('&', AText);
  if lNext = 0 then
    exit(AText);
  lBuilder := TStringBuilder.Create;
  try
    lPos := 1;
    while lNext > 0 do
    begin
      lBuilder.Append(Copy(AText, lPos, lNext - lPos));
      // Only a short stretch is searched, so that many loose ampersands stay cheap.
      lEnd := Pos(';', Copy(AText, lNext, cMaxEntityLength));
      if (lEnd > 0) and TryEntity(Copy(AText, lNext + 1, lEnd - 2), lValue) then
      begin
        lBuilder.Append(lValue);
        lPos := lNext + lEnd;
      end
      else
      begin
        lBuilder.Append('&');
        lPos := lNext + 1;
      end;
      lNext := PosEx('&', AText, lPos);
    end;
    lBuilder.Append(Copy(AText, lPos, MaxInt));
    Result := lBuilder.ToString;
  finally
    FreeAndNil(lBuilder);
  end;
end;

function TXmlParser.Run: TXmlNode;
var
  lIsEmpty: Boolean;
begin
  SkipProlog;
  Result := OpenElement(lIsEmpty);
  try
    if not lIsEmpty then
    begin
      ReadContent(Result);
    end;
  except
    FreeAndNil(Result);
    raise;
  end;
end;

{ TXml }

class function TXml.Parse(const AText: string): TXmlNode;
var
  lParser: TXmlParser;
begin
  lParser := TXmlParser.Create(AText);
  try
    Result := lParser.Run;
  finally
    FreeAndNil(lParser);
  end;
end;

end.
