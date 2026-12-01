using System.Globalization;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace PhotoTrail.Windows;

public sealed record PhotoReadResult(string FilePath, PhotoDocument? Document, string? Error);

public sealed class PhotoDocument
{
    public static readonly IReadOnlyList<string> EditableTags = Array.AsReadOnly(new[] { "XMP-dc:Creator", "XMP-dc:Title", "XMP-dc:Description", "XMP-dc:Subject", "XMP-exif:DateTimeOriginal", "XMP-exif:GPSLatitude", "XMP-exif:GPSLongitude", "XMP-exif:GPSAltitude", "XMP-exif:GPSAltitudeRef", "XMP-exif:GPSMapDatum", "XMP-exif:GPSProcessingMethod", "XMP-exif:GPSDateTime", "XMP-photoshop:Country", "XMP-photoshop:State", "XMP-photoshop:City", "XMP-iptcCore:Location", "XMP-iptcCore:CountryCode", "XMP-dc:Rights", "XMP-xmp:Rating", "XMP-xmp:Label", "XMP-tiff:Make", "XMP-tiff:Model", "XMP-aux:Lens", "XMP-aux:LensSerialNumber", "XMP-exif:DateTimeDigitized", "XMP-xmp:CreateDate", "XMP-xmp:ModifyDate", "XMP-exif:ExposureTime", "XMP-exif:FNumber", "XMP-exif:ISO", "XMP-exif:FocalLength", "XMP-exif:ExposureCompensation", "XMP-exif:ExposureProgram", "XMP-exif:WhiteBalance" }.Concat(MetadataFields.ExifText).Concat(MetadataFields.DateGroups.Keys).Concat(MetadataIptc.Fields.Keys).Concat(MetadataFields.ExifNumeric.Keys).Concat(MetadataTimes.Fields).ToArray());
    internal string MainDateTag => SidecarPath is not null || FileType=="XMP" || NewSidecarEditing ? "XMP-xmp:CreateDate" : FileType=="JPEG" ? "Composite:SubSecDateTimeOriginal" : "XMP-exif:DateTimeOriginal";
    public string FilePath { get; }
    public string? SidecarPath { get; }
    public JsonElement Embedded { get; }
    public JsonElement? Sidecar { get; }
    public string SourceHash { get; }
    public InspectorValue[]? Inspection {get;internal set;}
    public string InspectionError {get;internal set;}="";
    internal SourceTimes? Times {get;private set;}
    internal string TimeZoneSnapshot {get;private set;}=MetadataTimes.Zone;
    internal MetadataIptc? Iptc {get;private set;}
    public string? SidecarHash { get; }
    private readonly Dictionary<string, string> draft = [];
    public IReadOnlyDictionary<string, string> Draft => draft;
    internal long DraftRevision { get; private set; }
    bool detachedBatch;
    readonly HashSet<string> mapDraftFields=new(StringComparer.Ordinal);
    internal bool ClearLocationRequested {get;private set;}
    internal string SessionZoneId {get;private set;}=SessionTime.InitialZone;
    internal DraftContext Context=>new(mapDraftFields.ToArray(),ClearLocationRequested);
    internal void RestoreContext(DraftContext context){mapDraftFields.Clear();mapDraftFields.UnionWith(context.MapFields.Where(draft.ContainsKey));ClearLocationRequested=context.ClearLocation;}
    internal bool IsMapDraft(string tag)=>SavePlan.IsGps(tag)||mapDraftFields.Contains(tag);
    internal void MarkMapDraft(IEnumerable<string> tags){mapDraftFields.UnionWith(tags.Where(draft.ContainsKey));}
    internal void SetSessionZone(string id){_=TimeZoneInfo.FindSystemTimeZoneById(id);if(SessionZoneId==id)return;SessionZoneId=id;ChangedDraft();}
    internal static readonly string[] LocationRegionTags=["XMP-photoshop:Country","XMP-photoshop:State","XMP-photoshop:City","XMP-iptcCore:Location","XMP-iptcCore:CountryCode"];
    internal static readonly string[] LocationExifTags=["GPS:GPSLatitude","GPS:GPSLongitude","GPS:GPSLatitudeRef","GPS:GPSLongitudeRef","GPS:GPSAltitude","GPS:GPSAltitudeRef","GPS:GPSMapDatum","GPS:GPSProcessingMethod"];
    internal void StageLocationClear(){
        if(!CanStage||NewSidecarEditing||FileType is not("JPEG" or "XMP"))throw new InvalidOperationException("本格式定位清除未取得写入资格，草稿保持。");
        if(Inspection is null)throw new InvalidOperationException("定位来源尚未完整读取，未清除。");
        if(Inspection?.Where(p=>LocationExifTags.Contains(p.Canonical)).GroupBy(p=>p.Canonical).Any(g=>g.Count()>1)==true)throw new InvalidOperationException("定位来源实例不唯一，未清除。");
        var tags=new[]{"XMP-exif:GPSLatitude","XMP-exif:GPSLongitude","XMP-exif:GPSAltitude","XMP-exif:GPSAltitudeRef","XMP-exif:GPSMapDatum","XMP-exif:GPSProcessingMethod"}.Concat(LocationRegionTags).ToList();
        if(FileType=="JPEG"&&SidecarPath is null)tags.AddRange(new[]{"IPTC:City","IPTC:Province-State","IPTC:Sub-location","IPTC:Country-PrimaryLocationName","IPTC:Country-PrimaryLocationCode"}.Where(t=>Embedded.TryGetProperty(t,out _)));
        var pairedRegionTags=new[]{"IPTC:City","IPTC:Province-State","IPTC:Sub-location","IPTC:Country-PrimaryLocationName","IPTC:Country-PrimaryLocationCode"};
        if(!tags.Any(t=>Value(t).Length>0)&&!Embedded.EnumerateObject().Any(p=>(tags.Contains(p.Name)||LocationExifTags.Contains(p.Name)||pairedRegionTags.Contains(p.Name))&&Text(p.Value).Length>0))return;
        ClearLocationRequested=true;StageDraft(tags.ToDictionary(t=>t,_=>""));MarkMapDraft(tags);
    }
    internal bool IsBatchSnapshot=>detachedBatch;
    IReadOnlyDictionary<string,VerifiedPhotoDate?> dateSnapshot=new Dictionary<string,VerifiedPhotoDate?>();
    internal string DateReadFailure {get;private set;}="";
    internal VerifiedPhotoDate? VerifiedDate(string tag)=>dateSnapshot.GetValueOrDefault(Value(tag));
    internal VerifiedPhotoDate? VerifiedCaptureDate {get { try{return dateSnapshot.GetValueOrDefault(VerifiedPhotoDate.Bridge(BatchTrackMatch.Capture(this)??""));}catch(ArgumentException){return null;} }}
    IEnumerable<string> DateReadTexts() {
        foreach(var tag in EditableTags.Where(VerifiedMetadataDates.IsDate))yield return Value(tag);
        string? capture=null;try{capture=BatchTrackMatch.Capture(this);}catch(ArgumentException){}if(capture is not null)yield return VerifiedPhotoDate.Bridge(capture);
    }
    internal void AcceptDateInputs(VerifiedMetadataDates proof) {
        var next=new Dictionary<string,VerifiedPhotoDate?>(dateSnapshot);
        foreach(var pair in DateCandidates)next[pair.Value]=VerifiedPhotoDate.FromValidation(pair.Value,proof);dateSnapshot=next;
    }
    internal void UsePreparedDates(PhotoDocument frozen){dateSnapshot=frozen.dateSnapshot;RestoreContext(frozen.Context);}
    internal static async Task PrepareReadDatesAsync(IReadOnlyList<PhotoDocument> docs,CancellationToken token) {
        var revisions=docs.Select(d=>d.DraftRevision).ToArray();
        IReadOnlyDictionary<string,VerifiedPhotoDate?> result;
        try{result=await VerifiedPhotoDate.InspectAsync(docs.SelectMany(d=>d.DateReadTexts()),token);}
        catch(DateFailure error){token.ThrowIfCancellationRequested();foreach(var doc in docs){doc.dateSnapshot=new Dictionary<string,VerifiedPhotoDate?>();doc.DateReadFailure="共享日期读取不可用："+error.Code;}return;}
        if(docs.Select((d,i)=>d.DraftRevision!=revisions[i]).Any(x=>x))throw new InvalidOperationException("日期读取期间草稿已改变。");
        foreach(var doc in docs)doc.dateSnapshot=result;
    }
    internal readonly List<KeyValuePair<string,string>> DateCandidates=[];
    internal event Action? DraftChanged;
    private void ChangedDraft() { DraftRevision++; DraftChanged?.Invoke(); }
    public void ClearDraft() { draft.Clear();mapDraftFields.Clear();ClearLocationRequested=false; ChangedDraft(); }
    internal PhotoDocument BatchSnapshot() {
        var copy=new PhotoDocument(FilePath,SidecarPath,Embedded,Sidecar,SourceHash,SidecarHash);
        foreach(var pair in draft)copy.draft.Add(pair.Key,pair.Value);
        copy.RestoreContext(Context);copy.SessionZoneId=SessionZoneId;copy.Times=Times;copy.TimeZoneSnapshot=TimeZoneSnapshot;copy.Iptc=Iptc;copy.Inspection=Inspection;copy.InspectionError=InspectionError;copy.DraftRevision=DraftRevision;copy.dateSnapshot=dateSnapshot;copy.DateReadFailure=DateReadFailure;copy.detachedBatch=true;copy.NewSidecarEditing=NewSidecarEditing;return copy;
    }
    internal void ReplaceDraft(IReadOnlyDictionary<string,string> state) { draft.Clear();foreach(var pair in state)draft.Add(pair.Key,pair.Value);mapDraftFields.RemoveWhere(t=>!draft.ContainsKey(t));if(!draft.TryGetValue("XMP-exif:GPSLatitude",out var lat)||lat.Length>0||!draft.TryGetValue("XMP-exif:GPSLongitude",out var lon)||lon.Length>0)ClearLocationRequested=false; }
    internal void NotifyDraftChanged()=>ChangedDraft();
    public string FileType {get;}
    readonly HashSet<string> duplicateEmbeddedTags;
    readonly HashSet<string>? duplicateSidecarTags;
    internal bool HasDuplicateTag(string tag,bool xmp)=>(xmp?duplicateSidecarTags??duplicateEmbeddedTags:duplicateEmbeddedTags).Contains(tag);
    public bool CanEdit => InspectionError.Length==0 && (FileType is "JPEG" or "XMP" || (SidecarPath is not null &&
        FileType is "DNG" or "TIFF" or "HEIC" or "PNG" or "ARW" or "NEF" or "RAF" or "CR2" or "CR3" or "RW2" or "ORF" or "PEF"));

    internal bool NewSidecarEditing {get;private set;}
    internal bool CanCreateSidecar => InspectionError.Length==0 && SidecarPath is null && FileType is "JPEG" or "DNG";
    internal bool CanStage => InspectionError.Length==0 && (CanEdit || NewSidecarEditing && CanCreateSidecar);
    internal void SelectSidecarEditing(bool enabled) {
        if(NewSidecarEditing==enabled)return;
        if(enabled&&Draft.Keys.Any(t=>!t.StartsWith("XMP-",StringComparison.Ordinal)))throw new InvalidOperationException("EXIF／IPTC草稿绑定图内目标；不能切到新旁车。");
        if(!enabled && !CanEdit && Draft.Count>0)throw new InvalidOperationException("无旁车RAW草稿绑定新旁车；请先完成保存或明确放弃，不能改为图内副本。");
        NewSidecarEditing=enabled;ChangedDraft();
    }

    private PhotoDocument(string file, string? sidecar, JsonElement embedded, JsonElement? metadata, string hash, string? sidecarHash)
    {
        FilePath=file;SidecarPath=sidecar;Embedded=embedded;Sidecar=metadata;SourceHash=hash;SidecarHash=sidecarHash;
        FileType=embedded.TryGetProperty("File:FileType",out var type)?type.ToString():"";
        duplicateEmbeddedTags=DuplicateTags(embedded);
        duplicateSidecarTags=metadata is {} xmp?DuplicateTags(xmp):null;
    }
    static HashSet<string> DuplicateTags(JsonElement source)
    {
        var seen=new HashSet<string>(StringComparer.Ordinal);
        var duplicates=new HashSet<string>(StringComparer.Ordinal);
        foreach(var property in source.EnumerateObject())
        {
            var name=property.Name;
            if(!seen.Add(name))duplicates.Add(name);
        }
        return duplicates;
    }

    public static async Task<PhotoDocument> LoadAsync(ExifToolClient client, string file, CancellationToken cancellation = default, bool inspect = false)
    {
        file = Path.GetFullPath(file);
        var candidate = Path.ChangeExtension(file, ".xmp");
        var sidecar = !file.Equals(candidate, StringComparison.OrdinalIgnoreCase) && File.Exists(candidate) ? candidate : null;
        var hash = await HashAsync(file, cancellation);
        var sidecarHash = sidecar is null ? null : await HashAsync(sidecar, cancellation);
        var metadata = await client.ReadAsync(file, cancellation);
        JsonElement? external = sidecar is null ? null : await client.ReadAsync(sidecar, cancellation);
        var loaded=await VerifiedAsync(file,sidecar,metadata,external,hash,sidecarHash,cancellation);
        await PrepareReadDatesAsync(new[]{loaded},cancellation);if(inspect)await PrepareInspectionAsync(client,new[]{loaded},cancellation);await loaded.EnsureUnchangedAsync(cancellation);return loaded;
    }

    private static async Task<PhotoDocument> VerifiedAsync(string file, string? sidecar, JsonElement metadata, JsonElement? external, string hash, string? sidecarHash, CancellationToken cancellation)
    {
        if (metadata.ValueKind != JsonValueKind.Object || metadata.TryGetProperty("ExifTool:Error", out _) || metadata.TryGetProperty("Error", out _) ||
            ((!metadata.TryGetProperty("File:FileType", out var fileType) || fileType.ToString() != "XMP") &&
             (!metadata.TryGetProperty("File:MIMEType", out var mime) || !mime.ToString().StartsWith("image/", StringComparison.OrdinalIgnoreCase))))
            throw new InvalidDataException("文件内容不是图片或XMP，未导入。");
        if(ImportSource.Types.TryGetValue(Path.GetExtension(file),out var expected) &&
            (!metadata.TryGetProperty("File:FileType",out var actual) || actual.ToString()!=expected))
            throw new InvalidDataException("实际内容类型与候选扩展名不一致，未接纳。");
        if (metadata.TryGetProperty("ExifTool:Warning", out var warning) && warning.ToString().Contains("JPEG format error", StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("JPEG结构损坏，未导入。");
        if (external is { } sidecarMetadata && (sidecarMetadata.ValueKind != JsonValueKind.Object || sidecarMetadata.TryGetProperty("ExifTool:Error", out _) || sidecarMetadata.TryGetProperty("Error", out _) || !sidecarMetadata.TryGetProperty("File:FileType", out var sidecarType) || sidecarType.ToString() != "XMP"))
            throw new InvalidDataException("旁车元数据读取失败。");
        var candidate = Path.ChangeExtension(file, ".xmp");
        var paired = !file.Equals(candidate, StringComparison.OrdinalIgnoreCase) && File.Exists(candidate);
        if (paired != (sidecar is not null) || hash != await HashAsync(file, cancellation) || (sidecar is not null && sidecarHash != await HashAsync(sidecar, cancellation)))
            throw new IOException("读取期间文件或旁车关系已改变，请重新导入。");
        var doc=new PhotoDocument(file, sidecar, metadata, external, hash, sidecarHash);
        doc.Times=SourceTimes.Read(file);
        if(doc.FileType=="JPEG"){doc.Iptc=await MetadataIptc.ReadAsync(file,cancellation);doc.Iptc.CheckDecodedSource(metadata);}
        await doc.EnsureUnchangedAsync(cancellation);return doc;
    }

    public static async Task<IReadOnlyList<PhotoReadResult>> LoadBatchAsync(ExifToolClient client, IReadOnlyList<string> files, CancellationToken cancellation = default, bool inspect = false)
    {
        if (files.Count is < 1 or > 32 || files.Select(Path.GetFullPath).Distinct(StringComparer.OrdinalIgnoreCase).Count() != files.Count) throw new ArgumentException("批次需包含1至32个不同文件。");
        var prepared = new List<(string File, string? Sidecar, string Hash, string? SidecarHash)>();
        var results = new Dictionary<string,PhotoReadResult>(StringComparer.OrdinalIgnoreCase);
        foreach (var path in files)
        {
            cancellation.ThrowIfCancellationRequested(); var file = Path.GetFullPath(path);
            try
            {
                var candidate = Path.ChangeExtension(file, ".xmp");
                var sidecar = !file.Equals(candidate, StringComparison.OrdinalIgnoreCase) && File.Exists(candidate) ? candidate : null;
                prepared.Add((file, sidecar, await HashAsync(file, cancellation), sidecar is null ? null : await HashAsync(sidecar, cancellation)));
            }
            catch (OperationCanceledException) { throw; }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException) { results[file] = new(file, null, error.Message); }
        }
        IReadOnlyDictionary<string,JsonElement>? metadata = null;
        if (prepared.Count > 0)
        {
            var sources = prepared.SelectMany(item => item.Sidecar is null ? new[] { item.File } : new[] { item.File, item.Sidecar }).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
            try { metadata = await client.ReadManyAsync(sources, cancellation); }
            catch (OperationCanceledException) { throw; }
            // A bad input can make ExifTool fail the whole command; isolate it without dropping valid neighbours.
            catch (Exception error) when (error is IOException or InvalidDataException or JsonException or ArgumentException or TimeoutException) { }
        }
        foreach (var item in prepared)
        {
            cancellation.ThrowIfCancellationRequested();
            try
            {
                var embedded = metadata is null ? await client.ReadAsync(item.File, cancellation) : metadata[item.File];
                JsonElement? external = item.Sidecar is null ? null : metadata is null ? await client.ReadAsync(item.Sidecar, cancellation) : metadata[item.Sidecar];
                var photo = await VerifiedAsync(item.File, item.Sidecar, embedded, external, item.Hash, item.SidecarHash, cancellation);
                results[item.File] = new(item.File, photo, null);
            }
            catch (OperationCanceledException) { throw; }
            catch (Exception error) when (error is IOException or InvalidDataException or JsonException or ArgumentException or TimeoutException or UnauthorizedAccessException) { results[item.File] = new(item.File, null, error.Message); }
        }
        var loaded=files.Select(path=>results[Path.GetFullPath(path)]).ToArray();
        await PrepareReadDatesAsync(loaded.Where(r=>r.Document is not null).Select(r=>r.Document!).ToArray(),cancellation);
        if(inspect)await PrepareInspectionAsync(client,loaded.Where(r=>r.Document is not null).Select(r=>r.Document!).ToArray(),cancellation);
        for(int i=0;i<loaded.Length;i++)if(loaded[i].Document is {} photo)try{await photo.EnsureUnchangedAsync(cancellation);}catch(IOException error){loaded[i]=new(photo.FilePath,null,error.Message);}
        return loaded;
    }

    internal static async Task PrepareInspectionAsync(ExifToolClient client,IReadOnlyList<PhotoDocument> docs,CancellationToken token)
    {
        if(docs.Count==0)return;
        try {
            var paths=docs.SelectMany(d=>d.SidecarPath is null?new[]{d.FilePath}:new[]{d.FilePath,d.SidecarPath}).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
            var metadata=await client.ReadInspectionAsync(paths,token);
            foreach(var doc in docs) {
                try {
                    var entries=MetadataInspector.Parse(metadata[doc.FilePath],doc.FileType=="XMP"?"独立XMP":"原图").ToList();
                    entries.Add(new(doc.FileType=="XMP"?"独立XMP":"原图","File:FilePath",doc.FilePath));
                    if(doc.SidecarPath is not null){entries.AddRange(MetadataInspector.Parse(metadata[doc.SidecarPath],"旁车XMP"));entries.Add(new("旁车XMP","File:FilePath",doc.SidecarPath));}
                    await doc.EnsureUnchangedAsync(token);doc.Inspection=entries.Where(v=>!(MetadataTimes.IsSystem(v.Canonical)&&v.Role== (doc.FileType=="XMP"?"独立XMP":"原图"))).Concat(doc.Times is null?Array.Empty<InspectorValue>():MetadataTimes.Fields.Select(t=>new InspectorValue(doc.FileType=="XMP"?"独立XMP":"原图",t,doc.Times.Value(t)))).ToArray();doc.InspectionError="";
                }catch(OperationCanceledException){throw;}catch(Exception e)when(e is IOException or InvalidDataException or JsonException or UnauthorizedAccessException){doc.InspectionError="完整来源读取失败："+e.Message;}
            }
        }catch(OperationCanceledException){throw;}catch(Exception e)when(e is IOException or InvalidDataException or JsonException or TimeoutException or UnauthorizedAccessException){foreach(var doc in docs)doc.InspectionError="完整来源读取失败："+e.Message;}
    }

    public string Value(string tag)
    {
        if (draft.TryGetValue(tag, out var pending)) return pending;
        return MetadataFields.Original(this,tag);
    }

    public void SetDraft(IReadOnlyDictionary<string, string> changes)
    {
        if(changes.Any(p=>VerifiedMetadataDates.IsDate(p.Key)&&p.Value.Length>0))throw new InvalidOperationException("日期设置须经过异步共享验证。");
        SetDraftValues(changes);
    }
    internal void StageDraft(IReadOnlyDictionary<string,string> changes) {
        if(!detachedBatch) { SetDraft(changes);return; }
        SetDraftValues(changes);DateCandidates.AddRange(changes.Where(p=>VerifiedMetadataDates.IsDate(p.Key)&&p.Value.Length>0));
    }
    public async Task SetDraftAsync(IReadOnlyDictionary<string,string> changes,CancellationToken token=default) {
        var frozen=new Dictionary<string,string>(changes);var revision=DraftRevision;
        var dates=await VerifiedMetadataDates.CreateAsync(frozen,token);await SetDraftValidatedAsync(frozen,dates,revision,token);
    }
    internal async Task SetDraftValidatedAsync(IReadOnlyDictionary<string,string> frozen,VerifiedMetadataDates dates,long revision,CancellationToken token) {
        await EnsureUnchangedAsync(token);
        if(revision!=DraftRevision)throw new InvalidOperationException("日期验证期间草稿已改变。");
        dates.Require(frozen);MetadataFields.Require(this,frozen);
        var next=new Dictionary<string,VerifiedPhotoDate?>(dateSnapshot);foreach(var pair in frozen.Where(p=>VerifiedMetadataDates.IsDate(p.Key)&&p.Value.Length>0))next[pair.Value]=VerifiedPhotoDate.FromValidation(pair.Value,dates);dateSnapshot=next;SetDraftValues(frozen);
    }
    void SetDraftValues(IReadOnlyDictionary<string,string> changes)
    {
        if (!CanStage) throw new InvalidOperationException("此格式目前仅支持读取；已有XMP旁车时可编辑旁车。");
        MetadataFields.Require(this,changes);
        foreach (var (tag, value) in changes)
        {
            mapDraftFields.Remove(tag);if(tag is "XMP-exif:GPSLatitude" or "XMP-exif:GPSLongitude"&&value.Length>0)ClearLocationRequested=false;
            var original = MetadataFields.Original(this,tag);
            var normalized = MetadataFields.IsList(tag) ? MetadataFields.FormatList(MetadataFields.List(value)) : value.Length > 0 && NumericRange(tag) is not null ? CheckedNumber(tag,value).ToString(CultureInfo.InvariantCulture) : MetadataTimes.Normalize(tag,value);
            // An explicit XMP coordinate clear must override the embedded GPS fallback in this session.
            var clearsEmbeddedGps=normalized.Length==0 && tag is ("XMP-exif:GPSLatitude" or "XMP-exif:GPSLongitude") && (ClearLocationRequested||Embedded.TryGetProperty(tag.Replace("XMP-exif:","GPS:"),out _));
            if (normalized == original && !clearsEmbeddedGps) draft.Remove(tag); else draft[tag] = normalized;
        }
        ChangedDraft();
    }

    internal static void ValidateDatePageShape(string tag,string value)
    {
        if(!VerifiedMetadataDates.IsDate(tag) || !EditableTags.Contains(tag) || value.Length is < 19 or > 128 || value.Any(char.IsControl))
            throw new ArgumentException("日期字段或文字不在允许范围。");
        _=new UTF8Encoding(false,true).GetByteCount(value);
    }
    internal void ApplyDatePage(DatePagePreview preview)
    {
        // The capability checks this exact document, source value and draft revision; no general bypass flag.
        var tag=preview.TargetFor(this);mapDraftFields.Remove(tag);var value=preview.ValueFor(this);var verified=VerifiedPhotoDate.FromPage(preview,this);
        ValidateDatePageShape(tag,value);MetadataFields.Require(this,new Dictionary<string,string>{{tag,value}});
        var original=MetadataFields.Original(this,tag);
        if(value==original)draft.Remove(tag);else draft[tag]=value;
        var next=new Dictionary<string,VerifiedPhotoDate?>(dateSnapshot);next[value]=verified;dateSnapshot=next;
        ChangedDraft();
    }

    public static Dictionary<string, string> PositionChanges(MapPoint point, double? altitude, string method)
    {
        if (!double.IsFinite(point.Latitude) || !double.IsFinite(point.Longitude) || point.Latitude is < -90 or > 90 || point.Longitude is < -180 or > 180) throw new ArgumentException("GPS坐标超出WGS-84范围。");
        var changes = new Dictionary<string, string>
        {
            ["XMP-exif:GPSLatitude"] = point.Latitude.ToString("0.########", CultureInfo.InvariantCulture),
            ["XMP-exif:GPSLongitude"] = point.Longitude.ToString("0.########", CultureInfo.InvariantCulture),
            ["XMP-exif:GPSMapDatum"] = "WGS-84", ["XMP-exif:GPSProcessingMethod"] = method,
            ["XMP-exif:GPSAltitude"] = altitude is { } height ? Math.Abs(height).ToString("0.########", CultureInfo.InvariantCulture) : "",
            ["XMP-exif:GPSAltitudeRef"] = altitude is { } value ? (value < 0 ? "1" : "0") : "",
            // Photo time does not imply GPS measurement time; never retain an old XMP measurement time for a new position.
            ["XMP-exif:GPSDateTime"] = ""
        };
        if (!double.IsFinite(point.Latitude) || !double.IsFinite(point.Longitude) || (altitude is { } elevation && !double.IsFinite(elevation))) throw new ArgumentException("定位数字必须有限。");
        ValidateChanges(changes);
        return changes;
    }

    public MapPoint? Position() => PositionWithDatum(false);
    internal MapPoint? PositionWithDatum(bool requireDatum)
    {
        var latitude = Value("XMP-exif:GPSLatitude"); var longitude = Value("XMP-exif:GPSLongitude");
        string datum;
        if (latitude.Length > 0 || longitude.Length > 0 || draft.ContainsKey("XMP-exif:GPSLatitude") || draft.ContainsKey("XMP-exif:GPSLongitude")) datum = Value("XMP-exif:GPSMapDatum");
        else
        {
            string EmbeddedValue(string tag) => Embedded.TryGetProperty(tag, out var value) ? Text(value) : "";
            latitude = EmbeddedValue("GPS:GPSLatitude"); longitude = EmbeddedValue("GPS:GPSLongitude");
            if (EmbeddedValue("GPS:GPSLatitudeRef") == "S") latitude = "-" + latitude.TrimStart('-');
            if (EmbeddedValue("GPS:GPSLongitudeRef") == "W") longitude = "-" + longitude.TrimStart('-');
            datum = EmbeddedValue("GPS:GPSMapDatum");
        }
        if (requireDatum && string.IsNullOrWhiteSpace(datum)) return null;
        if (datum.Length > 0 && datum.Replace("-", "").Replace(" ", "").ToUpperInvariant() != "WGS84") return null;
        return double.TryParse(latitude, NumberStyles.Float, CultureInfo.InvariantCulture, out var lat) &&
            double.TryParse(longitude, NumberStyles.Float, CultureInfo.InvariantCulture, out var lon) && double.IsFinite(lat) && double.IsFinite(lon) && lat is >= -90 and <= 90 && lon is >= -180 and <= 180 ? new(lon, lat) : null;
    }

    public static string WriteTag(string tag) => tag is "XMP-dc:Title" or "XMP-dc:Description" or "XMP-dc:Rights" ? tag+"-x-default" : tag;
    public static string BaseTag(string tag) => tag is "XMP-dc:Title-x-default" or "XMP-dc:Description-x-default" or "XMP-dc:Rights-x-default" ? tag[..^10] : tag;

    public static (double Minimum, double Maximum, bool Integer)? NumericRange(string tag) => MetadataFields.ExifNumeric.TryGetValue(tag,out var exif)?exif:tag switch
    {
        "XMP-exif:ExposureTime" => (0.000001,86400,false), "XMP-exif:FNumber" => (0.1,128,false),
        "XMP-exif:ISO" => (1,1000000,true), "XMP-exif:FocalLength" => (0.1,10000,false),
        "XMP-exif:ExposureCompensation" => (-100,100,false), "XMP-exif:ExposureProgram" => (0,8,true),
        "XMP-exif:WhiteBalance" => (0,1,true), _ => null
    };
    public static double CheckedNumber(string tag,string text)
    {
        var range = NumericRange(tag) ?? throw new ArgumentException("字段不是可编辑曝光参数。");
        if(MetadataFields.ExifNumeric.ContainsKey(tag)&&range.Integer&&text.Contains('/'))throw new ArgumentException("EXIF整数标签不接受分数。");
        var parts = text.Split('/');
        if (parts.Length is < 1 or > 2 || !double.TryParse(parts[0],NumberStyles.Float,CultureInfo.InvariantCulture,out var number) || !double.IsFinite(number))
            throw new ArgumentException("曝光参数使用有限数值或分数。");
        if (parts.Length == 2)
        {
            if (!double.TryParse(parts[1],NumberStyles.Float,CultureInfo.InvariantCulture,out var denominator) || !double.IsFinite(denominator) || denominator == 0)
                throw new ArgumentException("曝光参数分母必须是非零有限数值。");
            number /= denominator;
        }
        if (!double.IsFinite(number) || number < range.Minimum || number > range.Maximum || range.Integer && Math.Truncate(number) != number)
            throw new ArgumentException("曝光参数超出字段范围或须为整数："+tag);
        if(tag=="ExifIFD:ColorSpace"&&number is not(1 or 65535)||tag=="ExifIFD:MeteringMode"&&number is not(0 or 1 or 2 or 3 or 4 or 5 or 6 or 255))throw new ArgumentException("EXIF枚举不在明确白名单："+tag);
        return number;
    }

    public static void ValidateChanges(IReadOnlyDictionary<string, string> changes)
    {
        foreach (var (tag, value) in changes)
        {
            if (!EditableTags.Contains(tag) || value.Length > 8192 || value.Contains('\0')) throw new ArgumentException("字段或值不在允许范围。");
            _ = new UTF8Encoding(false,true).GetByteCount(value);
            MetadataTimes.Validate(tag,value);MetadataIptc.Validate(tag,value);
            if (value.Length > 0 && NumericRange(tag) is not null) _ = CheckedNumber(tag,value);
            if (tag == "XMP-xmp:Rating" && value is not ("" or "-1" or "0" or "1" or "2" or "3" or "4" or "5")) throw new ArgumentException("评分使用0至5的整数，-1表示拒绝；留空清除。");
            if (tag == "XMP-xmp:Label" && (value.Length > 256 || value.Any(char.IsControl))) throw new ArgumentException("标签最多256字且不可含控制字符。");
            if (tag is "XMP-photoshop:Country" or "XMP-photoshop:State" or "XMP-photoshop:City" or "XMP-iptcCore:Location" or "XMP-iptcCore:CountryCode")
            {
                if (value.Length > 256 || value.Any(char.IsControl)) throw new ArgumentException("地区字段最多256字且不可含控制字符。");
                if (tag == "XMP-iptcCore:CountryCode" && value.Length > 0 && (value.Length != 3 || value.Any(c => c is < 'A' or > 'Z'))) throw new ArgumentException("国家代码使用三个大写英文字母，例如CHN。");
            }
            if (value.Length > 0 && tag is "XMP-exif:GPSLatitude" or "XMP-exif:GPSLongitude" or "XMP-exif:GPSAltitude")
            {
                if (!double.TryParse(value, NumberStyles.Float, CultureInfo.InvariantCulture, out var number) || !double.IsFinite(number) ||
                    (tag.EndsWith("Latitude") && Math.Abs(number) > 90) || (tag.EndsWith("Longitude") && Math.Abs(number) > 180) ||
                    (tag.EndsWith("Altitude") && (number < 0 || number > uint.MaxValue))) throw new ArgumentException("GPS数值超出可写范围。");
            }
            if (tag == "XMP-exif:GPSAltitudeRef" && value is not ("" or "0" or "1")) throw new ArgumentException("GPS海拔方向无效。");
            if (tag == "XMP-exif:GPSMapDatum" && value is not ("" or "WGS-84")) throw new ArgumentException("当前只写入WGS-84基准。");
            if (tag == "XMP-exif:GPSProcessingMethod" && value is not ("" or "GPS" or "MANUAL")) throw new ArgumentException("定位来源无效。");
            if (tag == "XMP-exif:GPSDateTime" && value.Length > 0) throw new ArgumentException("当前仅清除旧XMP定位时间，不从照片时间猜测GPS测量时间。");
            if (MetadataFields.IsList(tag) && MetadataFields.FormatList(MetadataFields.List(value)).Length > 8192) throw new ArgumentException("列表规范文字超过8192字符边界。");
            if (value.Length != 0 && VerifiedMetadataDates.IsDate(tag)) { if(Encoding.UTF8.GetByteCount(value)>128)throw new ArgumentException("日期文字超过128字节边界。"); }
        }
    }

    public static string Text(JsonElement value) => value.ValueKind == JsonValueKind.Array
        ? string.Join("\n", value.EnumerateArray().Select(v => v.ToString())) : value.ToString();

    public async Task EnsureUnchangedAsync(CancellationToken cancellation = default)
    {
        if(Times is not null&&Times!=SourceTimes.Read(FilePath))throw new IOException("原图创建／修改时间已改变，来源版本失效。");
        if(Draft.Keys.Any(MetadataTimes.IsSystem)&&TimeZoneSnapshot!=MetadataTimes.Zone)throw new IOException("本机时区已改变；文件时间计划失效。");
        var candidate = Path.ChangeExtension(FilePath,".xmp");
        if (SourceHash != await HashAsync(FilePath,cancellation) ||
            (SidecarPath is not null && SidecarHash != await HashAsync(SidecarPath,cancellation)) ||
            (SidecarPath is null && !FilePath.Equals(candidate,StringComparison.OrdinalIgnoreCase) && File.Exists(candidate)))
            throw new IOException("原文件、旁车内容或旁车关系已改变，请重新导入。");
    }

    public static async Task<string> HashAsync(string path, CancellationToken cancellation = default)
    {
        await using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 81920, FileOptions.Asynchronous);
        return Convert.ToHexString(await SHA256.HashDataAsync(stream, cancellation));
    }
}

public static class MetadataCopy
{
    public static async Task<string> SaveAsync(ExifToolClient client,PhotoDocument photo,string folder,CancellationToken cancellation=default) {
        var frozen=new Dictionary<string,string>(photo.Draft);var proof=await VerifiedMetadataDates.CreateAsync(frozen,cancellation);
        return await SaveValidatedAsync(client,photo,folder,frozen,proof,cancellation);
    }
    internal static async Task<string> SaveValidatedAsync(ExifToolClient client, PhotoDocument photo,string folder,IReadOnlyDictionary<string,string> frozen,VerifiedMetadataDates dates,CancellationToken cancellation=default,string? inplaceRecord=null)
    {
        InplaceHistory.RequireClear([photo.FilePath,photo.SidecarPath??photo.FilePath],inplaceRecord);
        if (!photo.CanEdit || photo.Draft.Count == 0) throw new InvalidOperationException("没有可保存的草稿。");
        // Freeze only the requested fields; UI edits while saving cannot alter this operation.
        var changes=new Dictionary<string,string>(frozen);var revision=photo.DraftRevision;
        MetadataFields.Require(photo,changes);dates.Require(changes);
        var writes=MetadataFields.WriteChanges(changes).Where(p=>!MetadataTimes.IsSystem(p.Key)).ToDictionary(p=>p.Key,p=>p.Value);
        bool clearLocation=photo.ClearLocationRequested&&changes.TryGetValue("XMP-exif:GPSLatitude",out var latitudeClear)&&latitudeClear.Length==0&&changes.TryGetValue("XMP-exif:GPSLongitude",out var longitudeClear)&&longitudeClear.Length==0;
        if(clearLocation&&photo.FileType=="JPEG"){
            if(photo.NewSidecarEditing)throw new InvalidOperationException("新旁车清除组合未验证，未写入。");
            if(photo.SidecarPath is null)foreach(var tag in PhotoDocument.LocationExifTags.Where(t=>photo.Embedded.TryGetProperty(t,out _)))writes[tag]="";
        }
        if (!Directory.Exists(folder)) throw new DirectoryNotFoundException("输出文件夹不存在。");
        var output = Path.Combine(Path.GetFullPath(folder), Path.GetFileName(photo.FilePath));
        var sidecarOutput = photo.SidecarPath is null ? null : Path.ChangeExtension(output, ".xmp");
        if (File.Exists(output) || (sidecarOutput is not null && File.Exists(sidecarOutput))) throw new IOException("目标文件已存在，不会覆盖。");
        await photo.EnsureUnchangedAsync(cancellation);
        var temporary = Path.Combine(folder, ".phototrail-" + Guid.NewGuid().ToString("N"));
        SavePaths.CreateOwnedDirectory(temporary);
        var temporaryGuard=inplaceRecord is null?null:SavePaths.LockParents(Path.Combine(temporary,"boundary"),true);
        var stagedImage = Path.Combine(temporary, Path.GetFileName(photo.FilePath));
        var stagedSidecar = sidecarOutput is null ? null : Path.ChangeExtension(stagedImage, ".xmp");
        var valueFiles = new List<string>();
        bool movedImage = false;
        string? verifiedImageHash = null;
        try
        {
            await CopyNewAsync(photo.FilePath, stagedImage, cancellation);
            if (stagedSidecar is not null) await CopyNewAsync(photo.SidecarPath!, stagedSidecar, cancellation);
            if (photo.SourceHash != await PhotoDocument.HashAsync(stagedImage,cancellation) ||
                (stagedSidecar is not null && photo.SidecarHash != await PhotoDocument.HashAsync(stagedSidecar,cancellation)))
                throw new IOException("暂存副本与导入基线不一致，未写入元数据。");
            var writable = stagedSidecar ?? stagedImage;
            var arguments = new List<string> { "-charset", "filename=UTF8", "-charset", "exif=UTF8", "-n", "-overwrite_original" };
            if(clearLocation&&stagedSidecar is null&&photo.Embedded.TryGetProperty("GPS:GPSVersionID",out var gpsVersion))arguments.Add("-GPS:GPSVersionID="+gpsVersion.ToString());
            bool iptc=changes.Keys.Any(MetadataIptc.Fields.ContainsKey);
            if(iptc&&photo.Iptc!.Empty&&changes.Any(p=>MetadataIptc.Fields.ContainsKey(p.Key)&&p.Value.Length>0))arguments.Add("-IPTC:CodedCharacterSet=UTF8");
            if(iptc&&changes.Any(p=>MetadataIptc.Fields.ContainsKey(p.Key)&&p.Value.Length>0)) {arguments.Add("-charset");arguments.Add("IPTC=UTF8");}
            if(iptc&&changes.Where(p=>MetadataIptc.Fields.ContainsKey(p.Key)).All(p=>p.Value.Length==0)) {
                // ExifTool otherwise removes RecordVersion when the last application field is deleted; preserve its exact existing bytes.
                var versions=photo.Iptc!.Records.Where(r=>r.Record==2&&r.Id==0).ToArray();
                if(versions.Length==1&&versions[0].Value.Length==2)arguments.Add("-IPTC:ApplicationRecordVersion="+(versions[0].Value[0]*256+versions[0].Value[1]).ToString(CultureInfo.InvariantCulture));
            }
            if(writes.ContainsKey("ExifIFD:UserComment")) {arguments.Add("-api");arguments.Add("ExifUnicodeByteOrder=II");}
            foreach (var (tag, value) in writes)
            {
                var writeTag = PhotoDocument.WriteTag(tag);
                var values = MetadataFields.IsList(tag)
                    ? MetadataFields.List(value) : [value];
                if (values.Length == 0 || value.Length == 0) arguments.Add("-" + writeTag + "=");
                else foreach (var item in values)
                {
                    // Literal UTF-8 value files preserve newlines, quotes, $, @ and leading spaces.
                    var valueFile = Path.Combine(temporary, $"value-{valueFiles.Count}.txt");
                    await using(var valueOutput=new FileStream(valueFile,FileMode.CreateNew,FileAccess.Write,FileShare.None)){valueFiles.Add(valueFile);await valueOutput.WriteAsync(new UTF8Encoding(false).GetBytes(item),cancellation);}
                    arguments.Add("-" + writeTag + "<=" + valueFile);
                }
            }
            arguments.Add("--"); arguments.Add(writable);
            if(writes.Count>0)await client.RunAsync(arguments, cancellation,rejectWarnings:iptc||changes.Keys.Any(MetadataFields.ExifNumeric.ContainsKey));
            if(iptc)photo.Iptc!.Verify(await MetadataIptc.ReadAsync(stagedImage,cancellation),clearLocation?writes:changes);
            var result = await client.ReadAsync(writable, cancellation);
            foreach (var (tag, expected) in writes)
            {
                var actual = MetadataFields.Read(result,tag);
                var numericGps = tag is "XMP-exif:GPSLatitude" or "XMP-exif:GPSLongitude" or "XMP-exif:GPSAltitude";
                if (numericGps && expected.Length > 0)
                {
                    if (!double.TryParse(actual, NumberStyles.Float, CultureInfo.InvariantCulture, out var read) ||
                        !double.TryParse(expected, NumberStyles.Float, CultureInfo.InvariantCulture, out var target) || !double.IsFinite(read) || Math.Abs(read - target) > 0.00000001)
                        throw new InvalidDataException("GPS保存回读不一致：" + tag);
                }
                else if (PhotoDocument.NumericRange(tag) is not null && expected.Length > 0)
                {
                    var target = PhotoDocument.CheckedNumber(tag,expected);
                    if (!double.TryParse(actual,NumberStyles.Float,CultureInfo.InvariantCulture,out var read) || !double.IsFinite(read) || Math.Abs(read-target) > Math.Max(1e-12,Math.Abs(target)*(MetadataFields.IsApex(tag)?1e-6:1e-9)))
                        throw new InvalidDataException("曝光参数保存回读不一致："+tag);
                }
                else if (MetadataFields.IsList(tag) ? !MetadataFields.List(actual).SequenceEqual(MetadataFields.List(expected)) : actual != (MetadataIptc.Fields.ContainsKey(tag)?expected:expected.Replace("\r\n", "\n"))) throw new InvalidDataException("保存后字段回读不一致：" + tag);
            }
            bool exifRewrite=writes.Keys.Any(t=>!t.StartsWith("XMP-",StringComparison.Ordinal));
            var before = photo.Sidecar ?? photo.Embedded;
            foreach (var field in before.EnumerateObject())
            {
                if (writes.ContainsKey(field.Name) || field.Name.StartsWith("System:") || field.Name.StartsWith("File:") ||
                    field.Name.StartsWith("ExifTool:") || field.Name.StartsWith("Composite:") ||
                    // The extended-XMP packet digest necessarily changes when the packet is rebuilt.
                    field.Name is "SourceFile" or "XMP-x:XMPToolkit" or "XMP-xmpNote:HasExtendedXMP" || stagedSidecar is null && photo.FileType=="JPEG" && exifRewrite && field.Name=="IFD1:ThumbnailOffset") continue;
                if (!result.TryGetProperty(field.Name, out var after) || after.GetRawText() != field.Value.GetRawText())
                    throw new InvalidDataException("非目标元数据发生变化：" + field.Name);
            }
            if (stagedSidecar is not null)
            {
                if(clearLocation)await ClearPairedImageLocationAsync(client,photo,stagedImage,cancellation);
                else if (photo.SourceHash != await PhotoDocument.HashAsync(stagedImage, cancellation)) throw new InvalidDataException("图像副本内容改变。");
            }
            else if (photo.FileType == "JPEG")
            {
                if(!iptc&&await JpegApp13Async(photo.FilePath,cancellation)!=await JpegApp13Async(stagedImage,cancellation))throw new InvalidDataException("非目标APP13原始载荷改变，拒绝交付。");
                if(writes.Keys.Any(t=>!t.StartsWith("XMP-",StringComparison.Ordinal))) {
                    var complete=await client.ReadInspectionAsync([photo.FilePath,stagedImage],cancellation);
                    static string Canonical(string tag)=>tag.Split(':')[0]+":"+tag.Split(':')[^1];
                    bool Content(string name)=>name!="SourceFile"&&!(name.Split(':')[0] is "System" or "File" or "ExifTool" or "Composite")&&Canonical(name) is not("XMP-x:XMPToolkit" or "XMP-xmpNote:HasExtendedXMP")&&!(exifRewrite&&Canonical(name)=="IFD1:ThumbnailOffset");
                    var oldFields=complete[photo.FilePath].EnumerateObject().Where(f=>Content(f.Name)).GroupBy(f=>Canonical(f.Name));
                    var newFields=complete[stagedImage].EnumerateObject().Where(f=>Content(f.Name)).GroupBy(f=>Canonical(f.Name)).ToDictionary(g=>g.Key,g=>g.Select(f=>f.Value.GetRawText()).Order(StringComparer.Ordinal).ToArray());
                    foreach(var group in oldFields)if(!writes.ContainsKey(group.Key)&&(!newFields.TryGetValue(group.Key,out var values)||!group.Select(f=>f.Value.GetRawText()).Order(StringComparer.Ordinal).SequenceEqual(values)))throw new InvalidDataException("完整非目标来源实例改变："+group.Key);
                    // EXIF rebuilding relocates the thumbnail; compare its actual payload instead of its pointer.
                    var oldThumbnail=await client.RunBytesAsync(["-b","-ThumbnailImage","--",photo.FilePath],cancellation);
                    var newThumbnail=await client.RunBytesAsync(["-b","-ThumbnailImage","--",stagedImage],cancellation);
                    if(!oldThumbnail.SequenceEqual(newThumbnail))throw new InvalidDataException("EXIF缩略图载荷发生变化。");
                }
                if (await JpegPixelsAsync(photo.FilePath, cancellation) != await JpegPixelsAsync(stagedImage, cancellation))
                    throw new InvalidDataException("JPEG像素载荷发生变化。");
            }
            if(changes.Keys.Any(MetadataTimes.IsSystem))MetadataTimes.Apply(stagedImage,changes,photo.Times??throw new IOException("系统时间来源缺失。"));
            await photo.EnsureUnchangedAsync(cancellation);
            if(photo.DraftRevision!=revision)throw new InvalidOperationException("保存期间草稿revision已改变，副本未交付。");
            verifiedImageHash = await PhotoDocument.HashAsync(stagedImage, cancellation);
            cancellation.ThrowIfCancellationRequested();
            File.Move(stagedImage, output); movedImage = true;
            if (stagedSidecar is not null) File.Move(stagedSidecar, sidecarOutput!);
            if(changes.Keys.Any(MetadataTimes.IsSystem))MetadataTimes.Require(output,changes,photo.Times!);
            return output;
        }
        catch
        {
            if (inplaceRecord is null && !changes.Keys.Any(MetadataTimes.IsSystem) && movedImage && File.Exists(output) && verifiedImageHash == await PhotoDocument.HashAsync(output)) File.Delete(output);
            throw;
        }
        finally
        {
            temporaryGuard?.Dispose();
            // In-place records retain their complete stage, including partial or unconfirmed temporary files.
            if(inplaceRecord is null){foreach (var file in new[] { stagedImage, stagedSidecar }) if (file is not null && File.Exists(file)) File.Delete(file);foreach (var file in valueFiles) if (File.Exists(file)) File.Delete(file);Directory.Delete(temporary,recursive:false);}
        }
    }

    static async Task ClearPairedImageLocationAsync(ExifToolClient client,PhotoDocument photo,string staged,CancellationToken token){
        if(photo.FileType!="JPEG"||photo.SidecarPath is null||!photo.ClearLocationRequested)throw new InvalidOperationException("配对定位清除资格失效。");
        var allowed=PhotoDocument.LocationExifTags.Concat(PhotoDocument.LocationRegionTags).Concat(new[]{"XMP-exif:GPSLatitude","XMP-exif:GPSLongitude","XMP-exif:GPSAltitude","XMP-exif:GPSAltitudeRef","XMP-exif:GPSMapDatum","XMP-exif:GPSProcessingMethod","IPTC:City","IPTC:Province-State","IPTC:Sub-location","IPTC:Country-PrimaryLocationName","IPTC:Country-PrimaryLocationCode"}).ToHashSet(StringComparer.Ordinal);
        var changes=photo.Embedded.EnumerateObject().Where(p=>allowed.Contains(p.Name)).ToDictionary(p=>p.Name,_=>"");
        if(changes.Count==0){if(await PhotoDocument.HashAsync(staged,token)!=photo.SourceHash)throw new IOException("配对原图暂存身份改变。");return;}
        var iptc=changes.Keys.Any(MetadataIptc.Fields.ContainsKey);if(iptc)photo.Iptc!.Require(changes);
        var args=new List<string>{"-charset","filename=UTF8","-n","-overwrite_original"};
        if(photo.Embedded.TryGetProperty("GPS:GPSVersionID",out var gpsVersion))args.Add("-GPS:GPSVersionID="+gpsVersion.ToString());
        if(iptc){var version=photo.Iptc!.Records.Where(r=>r.Record==2&&r.Id==0).ToArray();if(version.Length==1&&version[0].Value.Length==2)args.Add("-IPTC:ApplicationRecordVersion="+(version[0].Value[0]*256+version[0].Value[1]).ToString(CultureInfo.InvariantCulture));}
        args.AddRange(changes.Keys.Select(t=>"-"+t+"="));args.Add("--");args.Add(staged);await client.RunAsync(args,token,rejectWarnings:true);
        var result=await client.ReadAsync(staged,token);foreach(var tag in changes.Keys)if(MetadataFields.Read(result,tag).Length>0)throw new InvalidDataException("配对原图定位清除回读失败："+tag);
        if(iptc)photo.Iptc!.Verify(await MetadataIptc.ReadAsync(staged,token),changes);
        foreach(var field in photo.Embedded.EnumerateObject()){
            if(changes.ContainsKey(field.Name)||field.Name=="SourceFile"||field.Name.StartsWith("System:",StringComparison.Ordinal)||field.Name.StartsWith("File:",StringComparison.Ordinal)||field.Name.StartsWith("ExifTool:",StringComparison.Ordinal)||field.Name.StartsWith("Composite:",StringComparison.Ordinal)||field.Name is "XMP-x:XMPToolkit" or "XMP-xmpNote:HasExtendedXMP" or "IFD1:ThumbnailOffset")continue;
            if(!result.TryGetProperty(field.Name,out var after)||after.GetRawText()!=field.Value.GetRawText())throw new InvalidDataException("配对原图非目标元数据改变："+field.Name);
        }
        var complete=await client.ReadInspectionAsync([photo.FilePath,staged],token);static string Key(string name)=>name.Split(':')[0]+":"+name.Split(':')[^1];
        bool Content(string name)=>name!="SourceFile"&&!(name.Split(':')[0] is "System" or "File" or "ExifTool" or "Composite")&&Key(name) is not("XMP-x:XMPToolkit" or "XMP-xmpNote:HasExtendedXMP" or "IFD1:ThumbnailOffset");
        var target=complete[staged].EnumerateObject().Where(p=>Content(p.Name)).GroupBy(p=>Key(p.Name)).ToDictionary(g=>g.Key,g=>g.Select(p=>p.Value.GetRawText()).Order(StringComparer.Ordinal).ToArray());
        foreach(var group in complete[photo.FilePath].EnumerateObject().Where(p=>Content(p.Name)).GroupBy(p=>Key(p.Name)))if(!changes.ContainsKey(group.Key)&&(!target.TryGetValue(group.Key,out var values)||!group.Select(p=>p.Value.GetRawText()).Order(StringComparer.Ordinal).SequenceEqual(values)))throw new InvalidDataException("配对原图完整非目标来源实例改变："+group.Key);
        if(!iptc&&await JpegApp13Async(photo.FilePath,token)!=await JpegApp13Async(staged,token))throw new InvalidDataException("配对非目标APP13改变。");
        var originalThumbnail=await client.RunBytesAsync(["-b","-ThumbnailImage","--",photo.FilePath],token);var clearedThumbnail=await client.RunBytesAsync(["-b","-ThumbnailImage","--",staged],token);
        if(!originalThumbnail.SequenceEqual(clearedThumbnail)||await JpegPixelsAsync(photo.FilePath,token)!=await JpegPixelsAsync(staged,token))throw new InvalidDataException("配对照片像素或缩略图改变。");
    }
    private static async Task CopyNewAsync(string source, string target, CancellationToken cancellation)
    {
        await using var input = new FileStream(source, FileMode.Open, FileAccess.Read, FileShare.Read, 81920, FileOptions.Asynchronous);
        await using var output = new FileStream(target, FileMode.CreateNew, FileAccess.Write, FileShare.None, 81920, FileOptions.Asynchronous);
        await input.CopyToAsync(output, cancellation);
    }

    public static Task<string> JpegPixelsAsync(string file, CancellationToken cancellation = default)=>JpegPayloadAsync(file,false,cancellation);
    internal static Task<string> JpegApp13Async(string file,CancellationToken cancellation)=>JpegPayloadAsync(file,true,cancellation);
    static async Task<string> JpegPayloadAsync(string file,bool app13,CancellationToken cancellation)
    {
        var bytes = await File.ReadAllBytesAsync(file, cancellation);
        if (bytes.Length < 4 || bytes[0] != 0xff || bytes[1] != 0xd8) throw new InvalidDataException("JPEG结构无效。");
        using var hash=IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        for (var index = 2; index + 3 < bytes.Length;)
        {
            if (bytes[index] != 0xff) throw new InvalidDataException("JPEG段边界无效。");
            while (index + 1 < bytes.Length && bytes[index + 1] == 0xff) index++;
            if (index + 3 >= bytes.Length) break;
            // Post-scan APP13 is already protected by the unchanged complete scan payload.
            if (bytes[index + 1] == 0xda) return Convert.ToHexString(app13?hash.GetHashAndReset():SHA256.HashData(bytes.AsSpan(index)));
            var length = (bytes[index + 2] << 8) + bytes[index + 3];
            if (length < 2 || index + 2 + length > bytes.Length) throw new InvalidDataException("JPEG段长度无效。");
            if(app13&&bytes[index+1]==0xed)hash.AppendData(bytes.AsSpan(index,length+2));
            index += length + 2;
        }
        throw new InvalidDataException("JPEG缺少像素扫描段。");
    }
}
