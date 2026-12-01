using System.Collections.ObjectModel;
using System.ComponentModel;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Web.WebView2.Core;
using Microsoft.Win32;

namespace PhotoTrail.Windows;

public partial class MainWindow : Window
{
    internal string[]? StartupPaths {get;init;}
    private readonly ObservableCollection<PhotoRow> photos = [];
    private readonly ObservableCollection<TrackRow> tracks = [];
    private CancellationTokenSource? mapUpdate;
    private int mapRevision;
    private bool mapReady;
    private string currentMapPage = MapMessage.Page;
    private int placeRequest;
    private bool placePending;
    private MapPoint? currentPreview;
    private bool clipboardGpsPreview;
    private double? previewAltitude;
    private string previewMethod = "MANUAL";
    private CancellationTokenSource? photoMapUpdate;
    private int photoRevision;
    int mapPhotoRevision;
    private CancellationTokenSource? operation;
    private bool busy, fillingEditor, mapStarted, mapConfigured, mapInitializing, mapNeedsReplacement;
    private PhotoRow[] previousSelection = [];
    private readonly SemaphoreSlim photoPreviewGate = new(1,1);
    private CancellationTokenSource? photoPreviewRequest;
    private PhotoDocument? previewDocument;
    private string previewOrientation="";
    private int photoPreviewRevision;

    public MainWindow() { L10n.InitializeForSettings(); InitializeComponent(); RenameDatePriority.Text=RenameOrderSettings.DefaultDatePriority; L10n.TranslateResources(Resources); CaptureEditorBaseline(); metadataBaseFont=FontSize; foreach(var field in Fields)fieldLabels[field.Tag]=field.Apply.Content.ToString()!.Replace(field.Tag,"").Trim(' ','·'); DatePlanChanged(this,new RoutedEventArgs()); photos.CollectionChanged+=PhotoPairsChanged;Photos.ItemsSource = photos;PhotoStrip.ItemsSource=System.Windows.Data.CollectionViewSource.GetDefaultView(photos); TrackList.ItemsSource = tracks;TrackDisplayRows.ItemsSource=tracks; ClipboardField.ItemsSource = Fields.Select(field => new { field.Tag, Name = fieldLabels[field.Tag]+" · "+field.Tag }).ToArray(); ClipboardField.SelectedIndex = 0; InitializePresetEditor();
        AddHandler(System.Windows.Controls.Primitives.ToggleButton.CheckedEvent,new RoutedEventHandler((s,e)=>{if(!fillingEditor)InvalidateDates();}));
        AddHandler(System.Windows.Controls.Primitives.ToggleButton.UncheckedEvent,new RoutedEventHandler((s,e)=>{if(!fillingEditor)InvalidateDates();}));
    }
    private (string Tag, CheckBox Apply, TextBox Value)[] Fields =>
    [ ("XMP-dc:Creator", AuthorApply, AuthorValue), ("XMP-dc:Title", TitleApply, TitleValue),
      ("XMP-dc:Description", DescriptionApply, DescriptionValue), ("XMP-dc:Subject", KeywordsApply, KeywordsValue),
      ("XMP-exif:DateTimeOriginal", DateApply, DateValue),
      ("XMP-exif:DateTimeDigitized", DigitizedApply, DigitizedValue), ("XMP-xmp:CreateDate", CreateDateApply, CreateDateValue),
      ("XMP-xmp:ModifyDate", ModifyDateApply, ModifyDateValue),
      ("XMP-photoshop:Country", CountryApply, CountryValue), ("XMP-photoshop:State", StateApply, StateValue),
      ("XMP-photoshop:City", CityApply, CityValue), ("XMP-iptcCore:Location", LocationApply, LocationValue),
      ("XMP-iptcCore:CountryCode", CountryCodeApply, CountryCodeValue),
      ("XMP-dc:Rights", RightsApply, RightsValue), ("XMP-xmp:Rating", RatingApply, RatingValue), ("XMP-xmp:Label", LabelApply, LabelValue),
      ("XMP-tiff:Make", MakeApply, MakeValue), ("XMP-tiff:Model", ModelApply, ModelValue),
      ("XMP-aux:Lens", LensApply, LensValue), ("XMP-aux:LensSerialNumber", LensSerialApply, LensSerialValue),
      ("XMP-exif:ExposureTime", ExposureTimeApply, ExposureTimeValue), ("XMP-exif:FNumber", FNumberApply, FNumberValue),
      ("XMP-exif:ISO", IsoApply, IsoValue), ("XMP-exif:FocalLength", FocalLengthApply, FocalLengthValue),
      ("XMP-exif:ExposureCompensation", ExposureBiasApply, ExposureBiasValue), ("XMP-exif:ExposureProgram", ExposureProgramApply, ExposureProgramValue),
      ("XMP-exif:WhiteBalance", WhiteBalanceApply, WhiteBalanceValue),
      ("IFD0:Artist", ExifArtistApply, ExifArtistValue),
      ("IFD0:ImageDescription", ExifDescriptionApply, ExifDescriptionValue),
      ("IFD0:Copyright", ExifCopyrightApply, ExifCopyrightValue),
      ("IFD0:Software", ExifSoftwareApply, ExifSoftwareValue),
      ("ExifIFD:UserComment", ExifCommentApply, ExifCommentValue),
      ("IFD0:Make", ExifMakeApply, ExifMakeValue),
      ("IFD0:Model", ExifModelApply, ExifModelValue),
      ("ExifIFD:SerialNumber", ExifSerialApply, ExifSerialValue),
      ("ExifIFD:LensMake", ExifLensMakeApply, ExifLensMakeValue),
      ("ExifIFD:LensModel", ExifLensModelApply, ExifLensModelValue),
      ("ExifIFD:LensSerialNumber", ExifLensSerialApply, ExifLensSerialValue),
      ("Composite:SubSecDateTimeOriginal", ExifCaptureApply, ExifCaptureValue),
      ("Composite:SubSecCreateDate", ExifCreateApply, ExifCreateValue),
      ("Composite:SubSecModifyDate", ExifModifyApply, ExifModifyValue),
      ("IPTC:By-line", IptcBylineApply, IptcBylineValue),
      ("IPTC:By-lineTitle", IptcBylineTitleApply, IptcBylineTitleValue),
      ("IPTC:Contact", IptcContactApply, IptcContactValue),
      ("IPTC:Keywords", IptcKeywordsApply, IptcKeywordsValue),
      ("IPTC:Headline", IptcHeadlineApply, IptcHeadlineValue),
      ("IPTC:Caption-Abstract", IptcCaptionApply, IptcCaptionValue),
      ("IPTC:ObjectName", IptcObjectNameApply, IptcObjectNameValue),
      ("IPTC:City", IptcCityApply, IptcCityValue),
      ("IPTC:Province-State", IptcProvinceApply, IptcProvinceValue),
      ("IPTC:Sub-location", IptcLocationApply, IptcLocationValue),
      ("IPTC:Country-PrimaryLocationName", IptcCountryApply, IptcCountryValue),
      ("IPTC:Country-PrimaryLocationCode", IptcCountryCodeApply, IptcCountryCodeValue),
      ("ExifIFD:ExposureTime", ExifExposureTimeApply, ExifExposureTimeValue),
      ("ExifIFD:ShutterSpeedValue", ExifShutterApply, ExifShutterValue),
      ("ExifIFD:FNumber", ExifFNumberApply, ExifFNumberValue),
      ("ExifIFD:ApertureValue", ExifApertureApply, ExifApertureValue),
      ("ExifIFD:MaxApertureValue", ExifMaxApertureApply, ExifMaxApertureValue),
      ("ExifIFD:ISO", ExifIsoApply, ExifIsoValue),
      ("ExifIFD:FocalLength", ExifFocalApply, ExifFocalValue),
      ("ExifIFD:FocalLengthIn35mmFormat", ExifFocal35Apply, ExifFocal35Value),
      ("ExifIFD:ExposureCompensation", ExifBiasApply, ExifBiasValue),
      ("ExifIFD:Flash", ExifFlashApply, ExifFlashValue),
      ("ExifIFD:ColorSpace", ExifColorApply, ExifColorValue),
      ("ExifIFD:ExposureMode", ExifModeApply, ExifModeValue),
      ("ExifIFD:ExposureProgram", ExifProgramApply, ExifProgramValue),
      ("ExifIFD:MeteringMode", ExifMeterApply, ExifMeterValue),
      ("ExifIFD:WhiteBalance", ExifWhiteApply, ExifWhiteValue),
      ("ExifIFD:Saturation", ExifSaturationApply, ExifSaturationValue),
      ("ExifIFD:Sharpness", ExifSharpnessApply, ExifSharpnessValue),
      ("IFD0:Orientation", ExifOrientationApply, ExifOrientationValue),
      ("IFD0:XResolution", ExifXResApply, ExifXResValue),
      ("IFD0:YResolution", ExifYResApply, ExifYResValue),
      ("IFD0:ResolutionUnit", ExifResUnitApply, ExifResUnitValue),
      ("IPTC:DateCreated", IptcDateApply, IptcDateValue),
      ("IPTC:TimeCreated", IptcTimeApply, IptcTimeValue),
      ("System:FileCreateDate", SystemCreateApply, SystemCreateValue),
      ("System:FileModifyDate", SystemModifyApply, SystemModifyValue) ];
    private PhotoRow[] Selected => Photos.SelectedItems.Cast<PhotoRow>().ToArray();

    private readonly string themePreferencePath = Environment.GetEnvironmentVariable("PHOTOTRAIL_THEME_FILE") ?? ThemePreference.DefaultPath;
    private bool restoringTheme;
    private void ThemeChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!IsLoaded) return;
#pragma warning disable WPF0001 // Native Fluent ThemeMode is experimental in the pinned .NET 10 SDK.
        Application.Current.ThemeMode = ThemeMode = ThemeChoice.SelectedIndex switch { 1 => System.Windows.ThemeMode.Light, 2 => System.Windows.ThemeMode.Dark, _ => System.Windows.ThemeMode.System };
        foreach (Window owned in OwnedWindows) owned.ThemeMode = ThemeMode;
#pragma warning restore WPF0001
        if (restoringTheme) return;
        try { ThemePreference.Save(themePreferencePath,ThemeChoice.SelectedIndex); ThemeStatus.Text = L10n.Message(L10n.Text("应用外观已保存为本机偏好，重启恢复；不改变Windows设置。")); }
        catch (Exception) { ThemeStatus.Text = L10n.Message(L10n.Text("本次外观已切换，但本机偏好未保存；已检测的损坏配置不覆盖。")); }
    }
    private void WindowKeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    {
        var modifiers = System.Windows.Input.Keyboard.Modifiers;
        if (e.Key == System.Windows.Input.Key.Escape && CloseOpenDropdown(this)) { e.Handled = true; return; }
        if (e.Key == System.Windows.Input.Key.Escape && (busy || checkingEnvironment)) { CancelRead(sender,e); e.Handled = true; return; }
        if (busy) return;
        if (e.Key == System.Windows.Input.Key.O && modifiers == System.Windows.Input.ModifierKeys.Control) { e.Handled = true; ReadPhoto(sender,e); }
        else if (e.Key == System.Windows.Input.Key.O && modifiers == (System.Windows.Input.ModifierKeys.Control | System.Windows.Input.ModifierKeys.Shift)) { e.Handled = true; ReadFolder(sender,e); }
        else if (e.Key == System.Windows.Input.Key.S && modifiers == System.Windows.Input.ModifierKeys.Control) { e.Handled = true; SaveCopies(sender,e); }
        else if (e.Key == System.Windows.Input.Key.F3 && modifiers == System.Windows.Input.ModifierKeys.None) { e.Handled = true; WorkspaceTabs.SelectedIndex = 0; PhotoSearch.Focus(); PhotoSearch.SelectAll(); }
    }

    private async void WindowLoaded(object sender, RoutedEventArgs e)
    {
        var arguments = StartupPaths??Environment.GetCommandLineArgs().Skip(1).ToArray();
        bool firstSetup=!File.Exists(UiPath)&&!File.Exists(settingsPath)&&!File.Exists(MapWorkspace.DefaultPath)&&arguments.Length==0;
        OutputFolder.Text = Environment.GetFolderPath(Environment.SpecialFolder.MyPictures);
        restoringTheme = true;
        try { ThemeChoice.SelectedIndex = ThemePreference.Read(themePreferencePath); ThemeStatus.Text = L10n.Message(L10n.Text("已读取本机外观偏好；不改变Windows设置。")); }
        catch (Exception) { ThemeStatus.Text = L10n.Message(L10n.Text("本机外观偏好不可读取，暂跟随系统；已有配置未覆盖。")); }
        finally { restoringTheme = false; }
        LoadSettings();await LoadInplaceRecords();LoadMetadataPresets();LoadMapWorkspace();
        RefreshGoogleKeyStatus();
        LoadLatestRenameJournal();LoadRenameSchemes();InitializeM3Rename();InitializeM4Map();InitializeM5Preferences();
        LoadTrackHistory();await LoadTrackSnapshotsAsync();
        try
        {
            var files = arguments.Where(path=>!path.StartsWith("--",StringComparison.Ordinal)).ToArray();
            await ImportAsync(files.Where(path => !IsTrack(path)));
            await ImportTracksAsync(await LegacyTrackInputsAsync(files));
        }
        catch (Exception error) { Status.Text = L10n.Message(L10n.Text("启动路径无法读取：") + L10n.Message(error.Message)); }
        if (arguments.Contains("--map")) WorkspaceTabs.SelectedIndex = 1;
        await Dispatcher.InvokeAsync(()=>{},System.Windows.Threading.DispatcherPriority.ContextIdle);
        RestoreLastMetadataPreset();
        if(firstSetup&&!ui.SetupCompleted)ShowSetupGuide(true);
    }
    private CancellationTokenSource? dependencyCheck;
    private bool checkingEnvironment;
    private async void CheckDependencies(object sender, RoutedEventArgs e)
    {
        if (busy || checkingEnvironment) return;
        checkingEnvironment = true; EnvironmentCheckButton.IsEnabled = false; RefreshM1Shell();
        dependencyCheck?.Dispose(); dependencyCheck = new();
        try
        {
            var lines = new List<string> { ".NET：" + Environment.Version, "Windows：" + Environment.OSVersion.Version,
                "WPF渲染偏好：" + System.Windows.Media.RenderOptions.ProcessRenderMode,
                "显示缩放：" + (System.Windows.Media.VisualTreeHelper.GetDpi(this).DpiScaleX * 100).ToString("F0") + "%" };
            try { lines.Add("WebView2：" + CoreWebView2Environment.GetAvailableBrowserVersionString()); }
            catch (Exception) { lines.Add("WebView2不可用：请安装Microsoft Edge WebView2 Runtime；元数据功能仍可使用。"); }
            DependencyStatus.Text = L10n.Message(string.Join("\n", lines) + L10n.Text("\n正在检查ExifTool…"));
            try
            {
                var version = (await Tool().RunAsync(["-ver"], dependencyCheck.Token, TimeSpan.FromSeconds(5))).Trim();
                lines.Add(version.Length <= 64 && version.All(c => char.IsAsciiDigit(c) || c == '.') ? "ExifTool：" + version : "ExifTool版本响应异常，请检查完整工具目录。");
            }
            catch (OperationCanceledException) { lines.Add("ExifTool检查已取消。"); }
            catch (Exception) { lines.Add("ExifTool不可用：请保留完整发行目录及随附文件。测试包应包含tools/exiftool/ExifTool.exe。"); }
            DependencyStatus.Text = L10n.Message(string.Join("\n", lines));
        }
        finally { checkingEnvironment = false; EnvironmentCheckButton.IsEnabled = true; RefreshM1Shell(); }
    }
    private void RefreshGoogleKeyStatus() => GoogleKeyStatus.Text = L10n.Message(File.Exists(GoogleKeyStore.DefaultPath) ? L10n.Text("已保存本机密钥；尚未联网验证，当前默认地图为OpenFreeMap。") : L10n.Text("尚未保存本机密钥；当前使用OpenFreeMap。"));
    private void SaveGoogleKey(object sender, RoutedEventArgs e)
    {
        try { GoogleKeyStore.Save(GoogleKeyStore.DefaultPath, GoogleKeyInput.Password); RefreshGoogleKeyStatus(); }
        catch (ArgumentException) { GoogleKeyStatus.Text = L10n.Message(L10n.Text("密钥格式无效：请输入20至256位英文字母、数字、横线或下划线。")); }
        catch (Exception) { GoogleKeyStatus.Text = L10n.Message(L10n.Text("本机密钥未保存；请检查本机存储访问，已有密钥保持不变。")); }
        finally { GoogleKeyInput.Clear(); }
    }
    private void ClearGoogleKey(object sender, RoutedEventArgs e)
    {
        if (busy || mapInitializing) { GoogleKeyStatus.Text = L10n.Message(L10n.Text("任务或地图初始化中，完成后再删除密钥。")); return; }
        try { GoogleKeyStore.Clear(GoogleKeyStore.DefaultPath); GoogleKeyInput.Clear(); if (currentMapPage == MapMessage.GooglePage) UseDefaultMap(sender, e); RefreshGoogleKeyStatus(); }
        catch (Exception) { GoogleKeyStatus.Text = L10n.Message(L10n.Text("本机密钥未删除；请检查本机存储访问。")); }
    }
    private void UseDefaultMap(object sender, RoutedEventArgs e)
    {
        if (busy || mapInitializing) return;
        currentMapPage = MapMessage.Page; RefreshGoogleKeyStatus(); SuspendMap();
        WorkspaceTabs.SelectedIndex = 1;
        if (mapConfigured) RetryMap(sender, e);
    }
    private void UseGoogleMap(object sender, RoutedEventArgs e)
    {
        if (busy || mapInitializing) return;
        try
        {
            if (GoogleKeyStore.Load(GoogleKeyStore.DefaultPath) is null) { GoogleKeyStatus.Text = L10n.Message(L10n.Text("请先保存本机密钥。")); return; }
            currentMapPage = MapMessage.GooglePage; SuspendMap(); WorkspaceTabs.SelectedIndex = 1;
            if (mapConfigured) RetryMap(sender, e);
        }
        catch (Exception) { GoogleKeyStatus.Text = L10n.Message(L10n.Text("本机密钥不可读取；请重新保存。")); }
    }
    private void ClearPlacePreview()
    {
        placeRequest++; placePending = false;placeQuery="";
        PlacePreview.Text = L10n.Text("地区查询只预览；Google Maps结果不自动写入照片。");
    }
    private async void LookupPlace(object sender, RoutedEventArgs e)
    {
        if (busy || !mapReady || currentMapPage != MapMessage.GooglePage || currentPreview is null)
        { PlacePreview.Text = L10n.Text("请先明确选择Google地图并预览一个位置。"); return; }
        var id = ++placeRequest; placePending = true;placeQuery="";
        PlacePreview.Text = L10n.Text("正在向Google Maps查询预览位置…");
        MapView.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(new { type = "geocode", id, point = currentPreview }));
        await Task.Delay(TimeSpan.FromSeconds(20));
        if (id == placeRequest && placePending) { placeRequest++; placePending = false; PlacePreview.Text = L10n.Text("Google Maps查询超时，未改照片。"); }
    }
    private RenamePlan? frozenRenamePlan;
    private int renameRevision;
    private bool renameRecoveryRequired;
    private string RenameJournalDirectory => Environment.GetEnvironmentVariable("PHOTOTRAIL_RENAME_HISTORY") ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PhotoTrail", "Windows", "RenameHistory");
    private void LoadLatestRenameJournal()
    {
        if (!Directory.Exists(RenameJournalDirectory)) return;
        try
        {
            var path = Directory.EnumerateFiles(RenameJournalDirectory, "rename-*.jsonl").OrderByDescending(File.GetLastWriteTimeUtc).FirstOrDefault();
            if (path is null) return;
            RenameJournalPath.Text = path;
            var record = RenameExecutor.ReadJournal(path);
            renameRecoveryRequired = !record.Complete && record.Files.Any(file => file.Current != file.Source);
            RenameStatus.Text = L10n.Message(renameRecoveryRequired ? L10n.Text("最近更名未完成，请先按记录恢复；元数据编辑暂不可用。") : L10n.Text("已载入最近执行记录，可核对或恢复。"));
        }
        catch (Exception) { renameRecoveryRequired = true; RenameStatus.Text = L10n.Message(L10n.Text("最近执行记录不可读取，请核对该记录及实际名称；元数据编辑暂不可用。")); }
    }
    private PhotoRow[] RenameSelection() {
        var selected=Selected;

        var targets=selected.ToHashSet();return photos.Where(targets.Contains).ToArray();
    }
    private void UpdateRenameButtons()
    {
        if (ExecuteRenameButton is not null) ExecuteRenameButton.IsEnabled = !busy && !renameRecoveryRequired && frozenRenamePlan is not null;
        if (FreezeRenameButton is not null) FreezeRenameButton.IsEnabled = !busy && !renameRecoveryRequired && Selected.Length > 0;
        if (RestoreRenameButton is not null) RestoreRenameButton.IsEnabled = !busy;
        if (RenameRules is not null) RenameRules.IsEnabled = !busy;
        if(RenameProcessingControls is not null)RenameProcessingControls.IsEnabled=!busy; if(RenameGroups is not null)RenameGroups.IsEnabled=!busy; if(RenameUndoOrder is not null)RenameUndoOrder.IsEnabled=CanMoveRenameGroups&&renameOrderUndo is not null;
        M3RefreshEnabled();RefreshSchemeControls();
        if (RenamePresetSaveButton is not null) RenamePresetSaveButton.IsEnabled = !busy && !renameRecoveryRequired;
        if (RenamePresetLoadButton is not null) RenamePresetLoadButton.IsEnabled = !busy && !renameRecoveryRequired;
        if (RenameJournalPath is not null) RenameJournalPath.IsEnabled = !busy;
        if (RecentTrackReadButton is not null) RecentTrackReadButton.IsEnabled = !busy;
        if (RecentTracks is not null) RecentTracks.IsEnabled = !busy;
    }
    private bool RenameHasDraft(IEnumerable<string> paths)
    {
        var affected = paths.ToHashSet(StringComparer.OrdinalIgnoreCase);
        return photos.Any(row => affected.Contains(row.Document.FilePath) && row.Document.Draft.Count > 0) || Fields.Any(field => field.Apply.IsChecked == true);
    }
    private async Task<int> RefreshRenamedPhotos(RenameResult result)
    {
        RemapRenameIdentities(result); var mappings = result.Files.ToDictionary(file => file.Source, file => file.Current, StringComparer.OrdinalIgnoreCase);
        var failures = 0; var selected = Selected.ToHashSet(); var affected = photos.Where(row => mappings.ContainsKey(row.Document.FilePath)).ToArray();
        fillingEditor = true;
        try
        {
            foreach (var row in affected)
            {
                var index = photos.IndexOf(row); var wasSelected = selected.Contains(row); photos.RemoveAt(index);
                try
                {
                    var document = await PhotoDocument.LoadAsync(Tool(), mappings[row.Document.FilePath],inspect:true);
                    var replacement = row.WithDocument(document); photos.Insert(index, replacement);
                    if (wasSelected) Photos.SelectedItems.Add(replacement);
                }
                catch (Exception) { failures++; }
            }
        }
        finally { fillingEditor = false; previousSelection = Selected; }
        ClearMatchMarker(); _ = PostPhotosAsync(); return failures;
    }
    private async void ExecuteRename(object sender, RoutedEventArgs e)
    {
        if (busy || renameRecoveryRequired || frozenRenamePlan is not { } plan) return;
        try{_=ReadRenameRules();RenameLaunchSupport.RequireAvailable(plan.SourceRules);}catch(Exception error){frozenRenamePlan=null;UpdateRenameButtons();RenameStatus.Text=L10n.Message(error.Message);return;}
        if (RenameHasDraft(plan.Files.Select(file => file.Source))) { RenameStatus.Text = L10n.Message(L10n.Text("存在草稿或未应用输入，未执行更名。")); return; }
        frozenRenamePlan = null; BeginOperation();
        try
        {
            var result = await Task.Run(() => RenameExecutor.ExecuteAsync(plan, RenameJournalDirectory, operation!.Token,
                (completed,total) => Dispatcher.BeginInvoke(() => { if (busy && !operation!.IsCancellationRequested) RenameStatus.Text = L10n.Message(L10n.Format("更名／核验：{0}/{1}；取消后按记录恢复。",completed,total)); })));
            renameRecoveryRequired = !result.Complete && result.Files.Any(file=>file.Current!=file.Source);
            var reloadFailures = await RefreshRenamedPhotos(result);
            RenamePreview.ItemsSource = result.Files; RenameViewChanged(this,new RoutedEventArgs());
            if (result.Journal.Length > 0) RenameJournalPath.Text = result.Journal;
            RenameStatus.Text = L10n.Message(result.Complete ? L10n.Text("更名及内容核验完成；执行记录已保存，可按记录恢复。") : L10n.Text("更名部分完成：") + result.Error + L10n.Text(" 实际名称与记录已保留；恢复前不可编辑元数据。"));
            if (reloadFailures > 0) RenameStatus.Text += L10n.Message(L10n.Format(" {0}个上下文未能重读，磁盘文件保留，实际路径见记录。",reloadFailures));
        }
        catch (OperationCanceledException) { RenameStatus.Text = L10n.Message(L10n.Text("执行准备已取消，未移动文件。")); }
        catch (Exception error) { RenameStatus.Text = L10n.Message(L10n.Text("未开始更名：") + L10n.Message(error.Message)); }
        finally { EndOperation(); }
    }
    private async void RestoreRename(object sender, RoutedEventArgs e)
    {
        if (busy || RenameJournalPath.Text.Trim().Length == 0) return;
        try
        {
            var path = RenameJournalPath.Text.Trim(); var record = RenameExecutor.ReadJournal(path);
            if (RenameHasDraft(record.Files.Select(file => file.Current))) { RenameStatus.Text = L10n.Message(L10n.Text("相关文件存在草稿或未应用输入，未恢复更名。")); return; }
            frozenRenamePlan = null; BeginOperation();
            try
            {
                var result = await Task.Run(() => RenameExecutor.RestoreAsync(path, RenameJournalDirectory, operation!.Token));
                renameRecoveryRequired = !result.Complete && result.Files.Any(file=>file.Current!=file.Source);
                var reloadFailures = await RefreshRenamedPhotos(result); RenamePreview.ItemsSource = result.Files; RenameViewChanged(this,new RoutedEventArgs());
                if (result.Journal.Length > 0) RenameJournalPath.Text = result.Journal;
                RenameStatus.Text = L10n.Message(result.Complete ? L10n.Text("按执行记录恢复完成；内容核验通过，恢复动作也有新记录。") : L10n.Text("恢复部分完成：") + result.Error + L10n.Text(" 实际名称见当前记录。"));
                if (reloadFailures > 0) RenameStatus.Text += L10n.Message(L10n.Format(" {0}个上下文未能重读，磁盘文件保留，实际路径见记录。",reloadFailures));
            }
            finally { EndOperation(); }
        }
        catch (OperationCanceledException) { RenameStatus.Text = L10n.Message(L10n.Text("恢复准备已取消，未移动文件。")); }
        catch (Exception error) { RenameStatus.Text = L10n.Message(L10n.Text("未开始恢复：") + L10n.Message(error.Message)); }
    }
    private IReadOnlyList<RenameRule> ReadRenameRules() { M3EnsureValid();var rules=RenamePlan.ParseRules(RenameRules.Text);RenameLaunchSupport.RequireAvailable(rules);return rules; }
    private async void RenameRulesChanged(object sender, RoutedEventArgs e)
    {
        if (RenameRules is null || RenamePreview is null || RenameStatus is null || RenameProcessingSort is null || RenameViewOrder is null || RenameViewFilter is null || fillingRenameControls) return;
        if(ReferenceEquals(sender,RenameRules)&&!m3Writing)M3LoadCards();
        renameRevision++; frozenRenamePlan = null; UpdateRenameButtons();RefreshSchemeControls();
        var revision=renameRevision;
        try
        {
            var rules = ReadRenameRules();
            var order=ReadRenameOrder();var roots=RenameSelection().Select(r=>RenameGroup.Key(r.Document.FilePath,order)).ToHashSet(StringComparer.OrdinalIgnoreCase); renameGroups=renameGroups.Where(g=>g.Members.Any(m=>roots.Contains(RenameGroup.Key(m.Path,order)))).ToArray();await RenderRenameGroupsAsync();
            if(revision!=renameRevision)return;RenameStatus.Text = L10n.Message(L10n.Text("名称预览已更新；请检查冲突并冻结计划后执行。"));
        }
        catch (Exception error) { if(revision!=renameRevision)return;RenamePreview.ItemsSource = null; RenameStatus.Text = L10n.Message(L10n.Text("未生成预览：") + L10n.Message(error.Message)); }
    }
    private async void FreezeRename(object sender, RoutedEventArgs e)
    {
        if (busy || renameRecoveryRequired || Selected.Length == 0) return;
        frozenRenamePlan = null; UpdateRenameButtons();
        if (Selected.Any(row => row.Document.Draft.Count > 0) || Fields.Any(field => field.Apply.IsChecked == true))
        { RenameStatus.Text = L10n.Message(L10n.Text("所选照片有草稿或未应用输入；请先保存副本并撤销源草稿，或明确撤销后再冻结。")); return; }
        try
        {
            var selected = RenameSelection(); var paths = selected.Select(row => row.Document.FilePath).ToArray(); var rules = ReadRenameRules();
            var revision = ++renameRevision; BeginOperation();
            try
            {
                await ReadRenameGroupsAsync(operation!.Token);await PrepareRenameDatesAsync(operation.Token); var included=IncludedRenameGroups();if(included.Length==0)throw new ArgumentException(L10n.Text("筛选后无参与组。"));if(included.Any(g=>g.Members.Any(m=>m.MetadataFailed)))throw new IOException(L10n.Text("参与组元数据读取失败，不能当成缺失冻结。"));var computed=ComputeRenameTargets(included,rules); var plan=await RenamePlan.BuildTargetsAsync(computed.Files.Select(f=>(f.Source,f.NewName)),operation!.Token,includeSidecars:false);var stepMap=computed.Files.ToDictionary(f=>f.Source,f=>f.Steps,StringComparer.OrdinalIgnoreCase);plan=plan with{Files=Array.AsReadOnly(plan.Files.Select(f=>f with{Steps=stepMap[f.Source]}).ToArray()),CounterUse=computed.Counters,GroupSettings=ReadRenameOrder(),SourceRules=rules.ToArray()}; foreach(var member in included.SelectMany(g=>g.Members))if(plan.Files.Single(f=>f.Source.Equals(member.Path,StringComparison.OrdinalIgnoreCase)).Hash!=member.Hash)throw new IOException(L10n.Text("预览元数据读取后源内容改变。"));
                if (revision != renameRevision) return;
                if (RenameHasDraft(plan.Files.Select(file=>file.Source))) throw new InvalidOperationException(L10n.Text("计划中的照片或旁车有草稿，未冻结。"));
                var versions = plan.Files.ToDictionary(file=>file.Source,file=>file.Hash,StringComparer.OrdinalIgnoreCase);
                foreach (var row in selected.Where(row=>versions.ContainsKey(row.Document.FilePath)))
                {
                    if (!Path.GetExtension(row.Document.FilePath).Equals(".xmp",StringComparison.OrdinalIgnoreCase) && (row.Document.SidecarPath is not null) != File.Exists(Path.ChangeExtension(row.Document.FilePath,".xmp"))) throw new IOException(L10n.Text("同名旁车关系已改变，请重新导入。"));
                    if (versions[row.Document.FilePath] != row.Document.SourceHash) throw new IOException(L10n.Text("照片已在外部改变，请重新导入。"));
                    if (row.Document.SidecarPath is { } sidecar && versions[sidecar] != row.Document.SidecarHash) throw new IOException(L10n.Text("旁车已在外部改变，请重新导入。"));
                }
                RenameGroups.ItemsSource=included; frozenRenamePlan = plan; RenamePreview.ItemsSource = plan.Files; RenameViewChanged(this,new RoutedEventArgs());
                RenameStatus.Text = L10n.Message(L10n.Format("已冻结{0}个物理文件（包含旁车），冲突检查与SHA256读取通过；尚未更名。",plan.Files.Count));
            }
            finally { EndOperation(); }
        }
        catch (OperationCanceledException) { frozenRenamePlan = null; RenameStatus.Text = L10n.Message(L10n.Text("冻结已取消，未改文件。")); }
        catch (Exception error) { frozenRenamePlan = null; RenameStatus.Text = L10n.Message(L10n.Text("计划未冻结：") + L10n.Message(error.Message)); }
    }
    private string[] recentTrackPaths = [];
    private void LoadTrackHistory()
    {
        try { recentTrackPaths = TrackHistory.Read(TrackHistory.DefaultPath); RecentTracks.ItemsSource = recentTrackPaths; if(recentTrackPaths.Length > 0) RecentTracks.SelectedIndex = 0; }
        catch (Exception) { TrackHistoryStatus.Text = L10n.Message(L10n.Text("轨迹历史不可读取，未自动覆盖；当前会话仍可导入。")); }
    }
    private async void ReadRecentTrack(object sender, RoutedEventArgs e)
    {
        if (!busy && RecentTracks.SelectedItem is string path) await ImportTracksAsync([path], reloadExisting:true);
    }
    private async Task RememberTrackAsync(string path)
    {
        try
        {
            // Preserve unreadable history rather than replacing it with this session's entries.
            var updated = await Task.Run(() => TrackHistory.RememberAndSave(TrackHistory.DefaultPath,path));
            recentTrackPaths = updated; RecentTracks.ItemsSource = recentTrackPaths; RecentTracks.SelectedIndex = 0;
            TrackHistoryStatus.Text = L10n.Message(L10n.Format("本机历史{0}项；重新读取会解析当前文件，不自动定位或写照片。",recentTrackPaths.Length));
        }
        catch (Exception) { TrackHistoryStatus.Text = L10n.Message(L10n.Text("轨迹已导入，历史未保存；已有记录保持。")); }
    }
    private static bool IsTrack(string path) => Path.GetExtension(path).ToLowerInvariant() is ".gpx" or ".kml" or ".kmz";
    private async void ReadTracks(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFileDialog { Multiselect = true, Filter = L10n.Text("轨迹|*.gpx;*.kml;*.kmz") };
        if (dialog.ShowDialog(this) == true) await ImportTracksAsync(dialog.FileNames);
    }
    private async Task ImportTracksAsync(IEnumerable<string> paths, bool reloadExisting = false)
    {
        var files = paths.ToArray();
        if (busy || files.Length == 0 || !DiscardEditor()) return;
        BeginOperation(); var added = 0; var refreshed = 0; var skipped = 0; var failures = new List<string>(); var cancelled = false;
        try
        {
            foreach (var path in files)
            {
                operation!.Token.ThrowIfCancellationRequested();
                var full = Path.GetFullPath(path);
                var existing = tracks.FirstOrDefault(row => row.Path.Equals(full, StringComparison.OrdinalIgnoreCase));
                if (!IsTrack(full)) { skipped++; continue; }
                Status.Text = L10n.Message(L10n.Text("读取轨迹：") + Path.GetFileName(full));
                try
                {
                    var source = await TrackSnapshots.ReadSourceAsync(full,operation.Token);
                    TrackSnapshot? saved=null;bool cacheReadable=true;
                    try{saved=TrackSnapshots.Read(TrackSnapshots.DefaultPath).FirstOrDefault(r=>r.Path.Equals(full,StringComparison.OrdinalIgnoreCase));}
                    catch(Exception){cacheReadable=false;TrackAdjustmentStatus.Text=L10n.Message(L10n.Text("调整记录不可读取，未覆盖；当前导入仅查看源轨迹。"));}
                    if(saved is null&&cacheReadable){try{await TrackSnapshots.SaveAsync(TrackSnapshots.DefaultPath,source,source,operation.Token);}catch(OperationCanceledException){throw;}catch(Exception){TrackWorkspaceStatus.Text=L10n.Message(L10n.Text("轨迹已读，缓存未保存；不可声称工作区可恢复。"));}}
                    var snapshot=existing?.Snapshot??saved??source;
                    if(snapshot.Original is null && saved is null && existing?.Snapshot.Original is null)snapshot=source;
                    var replacement = new TrackRow(snapshot){SourceUnavailable=snapshot.SourceHash!=source.SourceHash,Undo=existing?.Undo,Visible=existing?.Visible??true,MapPayload=existing is not null&&TrackAdjustment.SameCoordinates(existing.Data,snapshot.Data)?existing.MapPayload:null};
                    if(existing is not null&&!reloadExisting){existing.SourceUnavailable=existing.Snapshot.SourceHash!=source.SourceHash;skipped++;if(ReferenceEquals(TrackList.SelectedItem,existing)){InvalidateTrackAdjustment();ClearMatchMarker();RefreshTrackControls();}continue;}
                    if (existing is null) { tracks.Add(replacement); added++; }
                    else
                    {
                        var selected = ReferenceEquals(TrackList.SelectedItem,existing);
                        tracks[tracks.IndexOf(existing)] = replacement;
                        if(selected)TrackList.SelectedItem = replacement;
                        if(replacement.SourceUnavailable)failures.Add(Path.GetFileName(full)+"：来源改变，保留旧缓存；不作为刷新成功或匹配来源，请显式恢复原轨迹后接纳。");else refreshed++;
                    }
                    await RememberTrackAsync(full);
                }
                catch (OperationCanceledException) { throw; }
                catch (Exception error) { if(existing is not null){existing.SourceUnavailable=true;InvalidateTrackAdjustment();ClearMatchMarker();RefreshTrackControls();}failures.Add(Path.GetFileName(full) + "：" + error.Message); }
            }
        }
        catch (OperationCanceledException) { cancelled = true; }
        finally { EndOperation(); }
        if (TrackList.SelectedIndex < 0 && tracks.Count > 0) TrackList.SelectedIndex = 0;
        Status.Text = L10n.Message(L10n.Format("轨迹{0}：新增{1}，刷新{2}，跳过{3}，失败{4}。未改照片。",(cancelled ? L10n.Text("已取消") : L10n.Text("导入完成")),added,refreshed,skipped,failures.Count));
        if (reloadExisting && failures.Count > 0) Status.Text += L10n.Message(L10n.Text(" 会话中原有轨迹保留，请勿将其当作本次成功回读。"));
        ShowFailures(failures);RefreshTrackWorkspaceStatus();await PostTrackAsync(false);await SaveCurrentTrackWorkspaceAsync();
    }
    private async void TrackSelected(object sender, SelectionChangedEventArgs e)
    {
        InvalidateTrackAdjustment();
        var row = TrackList.SelectedItem as TrackRow;
        TrackInfo.Text = L10n.Message(row is null ? L10n.Text("未选择轨迹。") : L10n.Format("{0}：{1}段，{2}点；其中{3}点有时间。",row.Name,row.Data.Segments.Count,row.Data.Segments.Sum(s => s.Count),row.Data.Segments.Sum(s => s.Count(p => p.Time is not null))));
        MatchResult.Text = L10n.Message(L10n.Text("轨迹已切换；请重新预览匹配。尚未写入GPS。"));
        ClearMatchMarker();
        RefreshTrackControls();RefreshTrackWorkspaceStatus();if(!busy)await SaveCurrentTrackWorkspaceAsync();await PostTrackAsync();
    }
    private async void RemoveTrack(object sender, RoutedEventArgs e)
    {
        if (!busy && TrackList.SelectedItem is TrackRow row) { tracks.Remove(row);ClearMatchMarker();RefreshTrackWorkspaceStatus();await PostTrackAsync(false);await SaveCurrentTrackWorkspaceAsync(); Status.Text = L10n.Message(L10n.Text("轨迹已从会话移除，磁盘文件和历史缓存保留。")); }
    }
    private async Task PostTrackAsync(bool fit=true)
    {
        var revision = ++mapRevision; mapUpdate?.Cancel(); mapUpdate?.Dispose(); mapUpdate = new();
        if (!mapReady) return;
        var row = TrackList.SelectedItem as TrackRow; var cancellation = mapUpdate.Token;
        try
        {
            var payloads=new List<string>();foreach(var item in tracks.Where(r=>r.Visible).ToArray()){var snapshot=item.Snapshot;var cached=item.MapPayload??await Task.Run(()=>TrackMapPayload.Build(snapshot.Data,item.Name,cancellation),cancellation);if(revision!=mapRevision||!ReferenceEquals(item.Snapshot,snapshot))return;item.MapPayload=cached;payloads.Add(cached);}if(row?.Visible==true&&trackAdjustmentRow==row&&trackAdjustmentPreview is not null)payloads.Add(await Task.Run(()=>TrackMapPayload.Build(trackAdjustmentPreview,row.Name,cancellation,"preview"),cancellation));
            var payload=await Task.Run(()=>TrackMapPayload.Many(payloads,cancellation),cancellation);
            if (revision == mapRevision && !cancellation.IsCancellationRequested)
            { MapView.CoreWebView2.PostWebMessageAsJson(fit&&!userMapMoved?payload:payload.Replace("\"type\":\"tracks\"","\"type\":\"tracks-no-fit\"")); PostPreview(); }
        }
        catch (OperationCanceledException) { }
        catch (Exception error) { if(revision==mapRevision)TrackInfo.Text = L10n.Message(L10n.Text("轨迹显示失败：") + L10n.Message(error.Message)); }
    }
    private async void MatchTrack(object sender, RoutedEventArgs e)
    {
        if (busy) return;
        ClearMatchMarker();var matchingRevision=++trackMatchRevision;trackMatchPending++;
        try
        {
            if (TrackList.SelectedItem is not TrackRow row) throw new InvalidOperationException(L10n.Text("请先导入并选择轨迹。"));
            if (Selected.Length != 1) throw new InvalidOperationException(L10n.Text("请在元数据页选择一张照片。"));
            var snapshot=row.Snapshot;var revision=matchingRevision;var selection=Selected;var time=TrackReader.ParseTimestamp(MatchTimeValue.Text.Trim());var gap=ui.MatchGapMinutes;
            await TrackSnapshots.EnsureSourceAsync(snapshot);
            var result=await Task.Run(()=>snapshot.Data.Match(time,TimeSpan.FromMinutes(gap)));
            await TrackSnapshots.EnsureSourceAsync(snapshot);
            if(revision!=trackMatchRevision||gap!=ui.MatchGapMinutes||currentPreview is not null||!ReferenceEquals(row.Snapshot,snapshot)||!ReferenceEquals(TrackList.SelectedItem,row)||!Selected.SequenceEqual(selection)||TrackReader.ParseTimestamp(MatchTimeValue.Text.Trim())!=time)return;
            row.SourceUnavailable=false;
            MatchResult.Text = L10n.Message(result.Point is { } point ? L10n.Format("{0}：{1:F6}, {2:F6}，{3}。仅预览，未加入GPS草稿。",Selected[0].Name,point.Latitude,point.Longitude,result.Method) : L10n.Message(result.Reason));
            ClearPlacePreview(); clipboardGpsPreview = false; currentPreview = result.Point is { } matched ? new(matched.Longitude, matched.Latitude) : null;
            matchedTrackSource=result.Point is not null?snapshot:null;previewAltitude = result.Point?.Elevation; previewMethod = "GPS"; UpdateGpsButton();
            PostPreview();
        }
        catch (Exception error) { if(matchingRevision==trackMatchRevision&&currentPreview is null){ClearMatchMarker(); MatchResult.Text = L10n.Message(L10n.Text("匹配未执行：") + L10n.Message(error.Message));} }
        finally{trackMatchPending--;}
    }
    private void ClearMatchMarker()
    {
        InvalidateBatchTrack();trackMatchRevision++;matchedTrackSource=null;ClearPlacePreview(); clipboardGpsPreview = false; currentPreview = null; previewAltitude = null; previewMethod = "MANUAL"; UpdateGpsButton(); PostPreview();
    }
    private void PostPreview()
    {
        if (mapReady) MapView.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(new { type = "match-preview", point = currentPreview, focus = batchTrackViewing }));
    }
    private void UpdateGpsButton() => GpsDraftButton.IsEnabled = !ReferenceEquals(currentPreview,serviceQueryPoint) && !batchTrackViewing && !busy && !renameRecoveryRequired && currentPreview is not null && Selected.Length > 0 && Selected.All(row => row.Document.CanStage);
    private async void AddGpsDraft(object sender, RoutedEventArgs e)
    {
        var selected = Selected;var point=currentPreview;var revision=trackMatchRevision;
        var before=selected.Select(r=>new Dictionary<string,string>(r.Document.Draft)).ToArray();var draftRevisions=selected.Select(r=>r.Document.DraftRevision).ToArray();
        if(currentPreview is not null&&ReferenceEquals(currentPreview,serviceQueryPoint)){Status.Text=L10n.Message(L10n.Text("D06：Google查询坐标仅预览，持久写入许可未确认，未应用GPS草稿。"));return;}
        bool started=false;CancellationTokenSource? request=null;
        try
        {
            if (batchTrackViewing || busy || renameRecoveryRequired || currentPreview is null || Selected.Length == 0 || Selected.Any(row => !row.Document.CanStage)) throw new InvalidOperationException(L10n.Text("请选择可编辑照片，并先预览定位。"));
            BeginOperation();started=true;request=operation!;
            if(previewMethod=="GPS"&&!clipboardGpsPreview&&matchedTrackSource is {} source)await TrackSnapshots.EnsureSourceAsync(source,request.Token);
            foreach(var row in selected)await row.Document.EnsureUnchangedAsync(request.Token);
            request.Token.ThrowIfCancellationRequested();
            if(revision!=trackMatchRevision||!ReferenceEquals(point,currentPreview)||!Selected.SequenceEqual(selected)||selected.Select((r,i)=>!r.Document.CanStage||r.Document.DraftRevision!=draftRevisions[i]).Any(x=>x))throw new InvalidOperationException(L10n.Text("定位、选择或草稿已改变，请重新预览。"));
            var changes = PhotoDocument.PositionChanges(point, previewAltitude, previewMethod);
            var frozen=selected.Select(r=>r.Document.BatchSnapshot()).ToArray();foreach(var copy in frozen)copy.SetDraft(changes);
            var drafts=frozen.Select(d=>new Dictionary<string,string>(d.Draft)).ToArray();var changed=Enumerable.Range(0,selected.Length).Where(i=>!SameDraft(before[i],drafts[i])).ToArray();
            CommitBatchDrafts(selected,before,drafts,changed,frozen);
            RefreshPhotoRows(); RefreshSelection(); _ = PostPhotosAsync();
            Status.Text = L10n.Message(changed.Length==0?M4("GpsUnchanged"):M4Format("GpsApplied",changed.Length));
            MatchResult.Text=L10n.Message(Status.Text);
        }
        catch (Exception error) { if(revision==trackMatchRevision&&ReferenceEquals(point,currentPreview)&&Selected.SequenceEqual(selected)){ClearMatchMarker();Status.Text = L10n.Message(L10n.Text("GPS草稿未应用：") + L10n.Message(error.Message));} }
        finally{if(started&&ReferenceEquals(operation,request))EndOperation();}
    }
    private async Task PostPhotosAsync()
    {
        var revision = ++photoRevision; mapPhotoRevision=revision; photoMapUpdate?.Cancel(); photoMapUpdate?.Dispose(); photoMapUpdate = new();
        if (!mapReady) return;
        var selected = Selected.ToHashSet(); var markers = new List<PhotoMarker>();
        for (var index = 0; index < photos.Count; index++)
            if ((mapWorkspace?.State.SelectedOnly!=true||selected.Contains(photos[index]))&&photos[index].Document.Position() is { } position) markers.Add(new(index, photos[index].Name, position, selected.Contains(photos[index])));
        var focus = stripSelectionChange||userMapMoved?null:clipboardGpsPreview ? currentPreview : (TrackList.SelectedItem is null && Selected.Length == 1 ? Selected[0].Document.Position() : null);
        var cancellation = photoMapUpdate.Token;
        try
        {
            var payload = await Task.Run(() => TrackMapPayload.Photos(markers, revision, focus, cancellation), cancellation);
            if (revision == photoRevision && !cancellation.IsCancellationRequested) MapView.CoreWebView2.PostWebMessageAsJson(payload);
        }
        catch (OperationCanceledException) { }
        catch (Exception error) { Status.Text = L10n.Message(L10n.Text("照片标记暂不可用：") + L10n.Message(error.Message)); }
    }
    private ExifToolClient Tool()
    {
        var tool = Environment.GetEnvironmentVariable("PHOTOTRAIL_EXIFTOOL");
        var script = Environment.GetEnvironmentVariable("PHOTOTRAIL_EXIFTOOL_SCRIPT");
        var bundled = Path.Combine(AppContext.BaseDirectory, "tools", "exiftool", "ExifTool.exe");
        if (string.IsNullOrWhiteSpace(tool) && File.Exists(bundled)) tool = bundled;
        var config = Path.Combine(AppContext.BaseDirectory, "development-tool.json");
        if (string.IsNullOrWhiteSpace(tool) && File.Exists(config))
        {
            var settings = JsonSerializer.Deserialize<Dictionary<string, string>>(File.ReadAllText(config));
            tool = settings?.GetValueOrDefault("executable"); script = settings?.GetValueOrDefault("script");
        }
        if (string.IsNullOrWhiteSpace(tool)) throw new IOException(L10n.Text("未找到 ExifTool，请按 Windows 开发说明配置。"));
        return new(tool, script);
    }
    private async void ReadPhoto(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFileDialog { Multiselect = true, Filter = L10n.Text("照片与XMP|") + string.Join(";", ImportSource.Types.Keys.Select(x => "*" + x)) };
        if (dialog.ShowDialog(this) == true) await ImportAsync(dialog.FileNames);
    }
    private async void ReadFolder(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFolderDialog { Title = L10n.Text("导入文件夹（按当前递归设置）") };
        if (dialog.ShowDialog(this) != true) return;
        try { await ImportAsync([dialog.FolderName]); }
        catch (Exception error) { Status.Text = L10n.Message(L10n.Text("文件夹无法读取：") + L10n.Message(error.Message)); }
    }
    private async void FilesDropped(object sender, DragEventArgs e)
    {
        if (busy || importRunning || !e.Data.GetDataPresent(DataFormats.FileDrop)) return;
        try
        {
            var paths = (string[])e.Data.GetData(DataFormats.FileDrop);
            var files = paths;
            var pictures = files.Where(path => !IsTrack(path)).ToArray();
            await ImportAsync(pictures);
            if (pictures.Length > 0 && operation?.IsCancellationRequested == true) return;
            await ImportTracksAsync(await LegacyTrackInputsAsync(files));
        }
        catch (Exception error) { Status.Text = L10n.Message(L10n.Text("拖入失败：") + L10n.Message(error.Message)); }
    }
    private void PhotoSelected(object sender, SelectionChangedEventArgs e)
    {
        if (fillingEditor) return;
        if (!DiscardEditor())
        {
            fillingEditor = true; Photos.SelectedItems.Clear();
            foreach (var row in previousSelection) Photos.SelectedItems.Add(row);
            fillingEditor = false; return;
        }
        rereadSequence++;PhotoGpxInputChanged(this,new RoutedEventArgs());InvalidateDates();previousSelection = Selected; RenameRulesChanged(this, new RoutedEventArgs());
        QueueSelectionPresentation();
    }
    private void RefreshMatchPhoto()
    {
        MatchPhotoInfo.Text = L10n.Message(Selected.Length == 1 ? L10n.Text("匹配照片：") + Selected[0].Name + L10n.Text("；无时区时间须手动提供明确匹配时间。") : L10n.Text("单张手动时间匹配须选择一张照片；上方批量入口逐张使用照片拍摄时间。"));
        RefreshMatchTime();
        MatchResult.Text = L10n.Message(L10n.Text("照片选择已切换；请重新预览匹配。尚未写入GPS。"));
        ClearMatchMarker();
    }
    private void RefreshMatchTime()
    {
        MatchTimeValue.Text = "";
        if (Selected.Length != 1) return;
        try
        {
            if (SessionTime.Instant(Selected[0].Document.VerifiedCaptureDate,Selected[0].Document.SessionZoneId,out _) is { } time) MatchTimeValue.Text = time.ToString("O");
        }
        catch (ArgumentException) { }
    }
    private void RefreshPhotoRows()
    {
        foreach(var row in photos)row.NotifyChanged();ThumbnailsChanged?.Invoke();SyncPhotoStrip();
        var selected = Selected;
        fillingEditor = true;
        try { System.Windows.Data.CollectionViewSource.GetDefaultView(photos).Refresh(); }
        finally { fillingEditor = false; }
        if (!Selected.SequenceEqual(selected))
        {
            InvalidateDates();previousSelection = Selected; RefreshMatchPhoto(); RenameRulesChanged(this, new RoutedEventArgs());
        }
    }
    private bool changingPhotoView;
    private string photoSearch = "";
    private int photoFilter, photoSort;
    private void PhotoViewChanged(object sender, RoutedEventArgs e)
    {
        if (!IsLoaded || changingPhotoView) return;
        if (busy || InspectorHasInput())
        {
            changingPhotoView = true;
            try { PhotoSearch.Text = photoSearch; PhotoFilter.SelectedIndex = photoFilter; PhotoSort.SelectedIndex = photoSort; }
            finally { changingPhotoView = false; }
            Status.Text = L10n.Message(L10n.Text("请先结束任务或将输入加入草稿，再筛选/排序。")); return;
        }
        photoSearch = PhotoSearch.Text; photoFilter = PhotoFilter.SelectedIndex; photoSort = PhotoSort.SelectedIndex;
        if(!restoringSettings && !settings.PhotoSort[0].Equals(sortOptions[photoSort])){settings=settings with{Sorts=[sortOptions[photoSort]]};SaveSettings();}
        ApplyPhotoView();
        RefreshSelection(); Status.Text = L10n.Message(L10n.Text("列表已更新；隐藏照片与草稿仍保留在会话中。"));
    }
    private void RefreshPhotoCount() { RefreshM1Shell(); PhotoCount.Text = L10n.Message(L10n.Format("显示{0}／总计{1}；草稿{2}",Photos.Items.Count,photos.Count,photos.Count(row => row.Document.Draft.Count > 0))); }
    private void RefreshSelection()
    {
        fillingEditor = true;
        RefreshPhotoCount();
        RefreshInspector();
        if(RereadPhotosButton is not null)RereadPhotosButton.IsEnabled=!busy&&!renameRecoveryRequired&&Selected.Length>0;
        SyncSaveMode();
        var selected = Selected;
        var editable = !renameRecoveryRequired && selected.Length > 0 && selected.All(p => p.Document.CanStage);
        Editor.IsEnabled = !busy && editable;
        if (PresetControls is not null) PresetControls.IsEnabled = !busy && !renameRecoveryRequired;
        RefreshPresetLibraryControls();
        if (PresetApplyButton is not null) PresetApplyButton.IsEnabled = !busy && editable;
        UpdateGpsButton(); UpdateRenameButtons();RefreshBatchTrackControls();
        DraftActions.IsEnabled = !busy && !renameRecoveryRequired;
        FieldApplyButton.IsEnabled=editable;ClearSelectedDraftButton.IsEnabled=editable;UndoLastApplyButton.IsEnabled=!busy&&!renameRecoveryRequired&&LastApplyCurrent();
        DatePlanApplyButton.IsEnabled=CsvApplyButton.IsEnabled=!busy&&editable;
        if(dateEditorWindow is not null&&!dateEditorSelection.SequenceEqual(selected)){DatePlanApplyButton.IsEnabled=false;DatePlanPreview.Text=WText("SelectionChanged");}
        DateTarget.IsEnabled=DateMode.IsEnabled=CsvPath.IsEnabled=!busy;
        foreach(var box in new[]{DateYears,DateMonths,DateDays,DateHours,DateMinutes,DateSeconds,DateStart,DateEnd,DateStep,DateReplaceYear,DateReplaceMonth,DateReplaceDay,DateReplaceHour,DateReplaceMinute,DateReplaceSecond,DateFilenamePattern,DateFilenameTemplate})box.IsEnabled=!busy;
        M9RefreshSave();
        RemoveButton.IsEnabled = !busy && !importRunning && !renameRecoveryRequired && selected.Length > 0;
        UndoRemoveButton.IsEnabled = !busy && !importRunning && !renameRecoveryRequired && removedPhotos.Count>0;
        selectionSummaryText = selected.Length == 0 ? M1Text("EmptySelection") :
            M1Format("SelectedSummary",selected.Length,selected.Count(p=>p.Document.Draft.Count>0))+"\n"+
            M1Format("SourceSummary",selected.Count(p=>p.Document.SidecarPath is null&&p.Document.FileType!="XMP"),selected.Count(p=>p.Document.SidecarPath is not null||p.Document.FileType=="XMP"))+
            (selected.Length==1?"\n"+selected[0].Name:"")+(editable?"":"\n"+M1Text("ReadonlyReason"));
        RefreshM2SelectionSummary();
        foreach(var field in Fields)field.Apply.IsEnabled=field.Value.IsEnabled=selected.Length>0&&selected.All(p=>MetadataFields.CanEdit(p.Document,field.Tag));
        if(busy||preserveBatchEditor){fillingEditor=false;return;}
        foreach (var (tag, apply, value) in Fields)
        {
            var allowed=selected.Length>0&&selected.All(p=>MetadataFields.CanEdit(p.Document,tag));
            apply.IsEnabled=value.IsEnabled=allowed;
            var values = selected.Select(p => p.Document.Value(tag)).Distinct().ToArray();
            string source=tag.StartsWith("XMP-",StringComparison.Ordinal)?"XMP实际目标":MetadataIptc.Fields.ContainsKey(tag)?"IPTC图内来源；设置须明确UTF8，清除验证剩余原始字节":"EXIF原图精确来源";
            if(MetadataIptc.Fields.ContainsKey(tag))source+=" · "+(selected.Any(p=>p.Document.Iptc?.Error.Length>0)?"原始数据集读取失败":selected.Any(p=>p.Document.Iptc is {} i&&!i.Empty&&!i.Utf8)?"编码缺失／非UTF8／冲突：设置拒绝，仅明确清除可验证":selected.All(p=>p.Document.Iptc?.Empty==true)?"无IPTC：首次设置建立UTF8声明":"明确UTF8");
            value.ToolTip=source+" · "+tag+" · "+(selected.Any(p=>L10n.Message(p.Document.InspectionError).Length>0)?L10n.Text("读取失败／过期"):values.Length>1?L10n.Text("混合值"):values.FirstOrDefault()?.Length>0?L10n.Text("已读"):L10n.Text("缺失"))+(allowed?"":L10n.Text(" · 只读"));
            value.Text = values.Length == 1 ? values[0] : ""; apply.IsChecked = false;
        }
        CaptureEditorBaseline();
        RefreshInspector();
        fillingEditor = false;
        RefreshComparison();
        _ = RefreshPhotoPreviewAsync();
    }
    private void PhotoPreviewTabChanged(object sender, SelectionChangedEventArgs e)
    {
        if (ReferenceEquals(e.Source,sender)) { RefreshComparison(); _ = RefreshPhotoPreviewAsync(); }
    }
    private async Task RefreshPhotoPreviewAsync()
    {
        if (!IsLoaded || PhotoPreviewTab is null) return;
        var photo = Selected.Length == 1 ? Selected[0].Document : null;
        if (ReferenceEquals(photo,previewDocument)&&previewOrientation==photo?.Value("IFD0:Orientation")) return;
        photoPreviewRequest?.Cancel(); photoPreviewRequest?.Dispose(); photoPreviewRequest = null; photoPreviewRevision++;
        PhotoPreviewImage.Source = null; previewDocument = null;
        if (photo is null) { PhotoPreviewStatus.Text = L10n.Message(L10n.Text("请选择一张照片；无法合法解码的格式仅显示元数据。")); return; }
        if (!PhotoPreviewTab.IsSelected) return;
        previewDocument = photo;previewOrientation=photo.Value("IFD0:Orientation"); var revision = photoPreviewRevision;
        photoPreviewRequest = new(); var token = photoPreviewRequest.Token;
        PhotoPreviewStatus.Text = L10n.Message(L10n.Text("正在读取本机预览…"));
        try
        {
            await photoPreviewGate.WaitAsync(token);
            System.Windows.Media.Imaging.BitmapSource preview;
            try
            {
                var orientation = int.TryParse(photo.Value("IFD0:Orientation"),out var value) && value is >= 1 and <= 8 ? value : 1;
                preview = await LoadThumbnailAsync(photo,1024,System.Windows.Media.VisualTreeHelper.GetDpi(this).DpiScaleX,true,token);
            }
            finally { photoPreviewGate.Release(); }
            if (!IsLoaded || token.IsCancellationRequested || revision != photoPreviewRevision) return;
            PhotoPreviewImage.Source = preview;
            PhotoPreviewStatus.Text = L10n.Message(L10n.Format("{0} · {1}{2}×{3}；不修改原图。",Path.GetFileName(photo.FilePath),(ImportSource.Raw(photo.FileType) ? L10n.Text("内嵌JPEG预览") : L10n.Text("本机预览")),preview.PixelWidth,preview.PixelHeight));
        }
        catch (OperationCanceledException) { }
        catch (Exception error)
        {
            if (!IsLoaded || token.IsCancellationRequested || revision != photoPreviewRevision) return;
            previewDocument = null; PhotoPreviewStatus.Text = L10n.Message(L10n.Text("预览不可用：") + L10n.Message(error.Message));
        }
    }
    private void EditorChanged(object sender, TextChangedEventArgs e)
    {
        if (fillingEditor || !IsLoaded) return;
        InvalidateDates();
        foreach (var (_, apply, value) in Fields) if (ReferenceEquals(value, sender)) apply.IsChecked = true;
    }
    bool confirmingEditorDiscard;
    private bool DiscardEditor()
    {
        if (!InspectorHasInput()) return true;
        if (confirmingEditorDiscard) return false;
        confirmingEditorDiscard = true;
        try { return MessageBox.Show(advancedWindow ?? metadataWindow ?? this, L10n.Text("输入尚未加入草稿。放弃这次输入？"), "PhotoTrail", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) == MessageBoxResult.Yes; }
        finally { confirmingEditorDiscard = false; }
    }
    private void CopyGpsClipboard(object sender, RoutedEventArgs e)
    {
        if (busy || renameRecoveryRequired) return;
        try
        {
            if (Fields.Any(field => field.Apply.IsChecked == true)) throw new InvalidOperationException(L10n.Text("请先将输入加入草稿再复制当前值。"));
            var selected = Selected;
            if (selected.Length != 1 || selected[0].Document.Position() is not { } point) throw new InvalidOperationException(L10n.Text("请选择一张有可用WGS-84坐标的照片。"));
            Clipboard.SetText(MetadataClipboard.CopyGps(point));
            Status.Text = L10n.Message(L10n.Text("GPS坐标已复制（包含坐标草稿）；不复制海拔、测量时间或地区。"));
        }
        catch (Exception error) { Status.Text = L10n.Message(L10n.Text("GPS未复制：") + L10n.Message(error.Message)); }
    }
    private void PreviewGpsClipboard(object sender, RoutedEventArgs e)
    {
        if (busy || renameRecoveryRequired) return;
        try
        {
            if (Selected.Length == 0 || Selected.Any(row => !row.Document.CanStage)) throw new InvalidOperationException(L10n.Text("请选择可编辑的目标照片。"));
            if (Fields.Any(field => field.Apply.IsChecked == true)) throw new InvalidOperationException(L10n.Text("请先处理未应用字段输入。"));
            if (!Clipboard.ContainsText()) throw new InvalidOperationException(L10n.Text("剪贴板没有可用文字。"));
            var point = MetadataClipboard.ReadGps(Clipboard.GetText());
            InvalidateBatchTrack();ClearPlacePreview(); clipboardGpsPreview = false; currentPreview = point; previewAltitude = null; previewMethod = "MANUAL";
            clipboardGpsPreview = true; WorkspaceTabs.SelectedIndex = 1; UpdateGpsButton(); PostPreview(); _ = PostPhotosAsync();
            MatchResult.Text = L10n.Message(L10n.Format("剪贴板WGS-84坐标预览：{0:F8}, {1:F8}；目标{2}张。核对后明确加入GPS草稿；海拔/测量时间未知，会清除旧XMP值。",point.Latitude,point.Longitude,Selected.Length));
            Status.Text = L10n.Message(L10n.Text("剪贴板GPS仅预览；尚未加入草稿或写入照片。"));
        }
        catch (Exception error) { Status.Text = L10n.Message(L10n.Text("GPS剪贴板未预览：") + L10n.Message(error.Message)); }
    }
    private void CopyField(object sender, RoutedEventArgs e)
    {
        if (busy || renameRecoveryRequired) return;
        try
        {
            if (Fields.Any(field => field.Apply.IsChecked == true)) throw new InvalidOperationException(L10n.Text("请先将输入加入草稿再复制当前值。"));
            if (ClipboardField.SelectedValue is not string tag) throw new InvalidOperationException(L10n.Text("请选择复制字段。"));
            var value = MetadataClipboard.CommonValue(Selected.Select(row => row.Document.Value(tag)));
            Clipboard.SetText(value); Status.Text = L10n.Message(L10n.Text("原始字段值已复制到系统剪贴板；未修改照片。"));
        }
        catch (Exception error) { Status.Text = L10n.Message(L10n.Text("字段未复制：") + L10n.Message(error.Message)); }
    }
    private async void PasteFields(object sender, RoutedEventArgs e)
    {
        if (busy || renameRecoveryRequired) return;
        try
        {
            if (Selected.Length == 0 || Selected.Any(row => !row.Document.CanStage)) throw new InvalidOperationException(L10n.Text("请选择可编辑照片。"));
            if (!Clipboard.ContainsText()) throw new InvalidOperationException(L10n.Text("剪贴板没有可用文字。"));
            var clipboard=Clipboard.GetText();var targets=Fields.Where(field=>field.Apply.IsChecked==true).Select(field=>field.Tag).ToArray();var selected=Selected;
            var changes=MetadataClipboard.Prepare(clipboard,targets);
            await ValidateEditorDatesAsync(changes);
            if(!Selected.SequenceEqual(selected)||!Clipboard.ContainsText()||Clipboard.GetText()!=clipboard||!Fields.Where(field=>field.Apply.IsChecked==true).Select(field=>field.Tag).SequenceEqual(targets))throw new InvalidOperationException(L10n.Text("剪贴板、字段或选择已改变，未填入。"));
            fillingEditor = true;
            try { foreach (var (tag, _, value) in Fields) if (changes.TryGetValue(tag, out var text)) value.Text = text; }
            finally { fillingEditor = false; }
            Status.Text = L10n.Message(L10n.Text("剪贴板文字已填入勾选字段；请核对再加入草稿，尚未写入文件。"));
        }
        catch (Exception error) { Status.Text = L10n.Message(L10n.Text("剪贴板未填入：") + L10n.Message(error.Message)); }
    }

    private void FillEditor(IReadOnlyDictionary<string,string> changes)
    {
        fillingEditor = true;
        try
        {
            foreach(var (tag,apply,value) in Fields)
            {
                apply.IsChecked = changes.ContainsKey(tag);
                if(changes.TryGetValue(tag,out var text))value.Text = text;
            }
        }
        finally { fillingEditor = false; }
    }
    private void ChooseXmp(object sender,RoutedEventArgs e)
    {
        if(busy)return;
        var dialog = new OpenFileDialog { Title=L10n.Text("选择XMP字段来源"),Filter="XMP|*.xmp",CheckFileExists=true };
        if(dialog.ShowDialog(this)==true)XmpPath.Text = dialog.FileName;
    }
    private async void ImportXmp(object sender,RoutedEventArgs e)
    {
        if(busy || renameRecoveryRequired)return;
        try
        {
            if(Selected.Length == 0 || Selected.Any(row=>!row.Document.CanStage))throw new InvalidOperationException(L10n.Text("请先选择可编辑照片。"));
            if(InspectorHasInput())throw new InvalidOperationException(L10n.Text("请先将现有输入加入草稿或撤销输入。"));
            var path = XmpPath.Text; var selected = Selected;var frozen=selected.Select(r=>r.Document.BatchSnapshot()).ToArray(); XmpImport result;
            BeginOperation();
            try {
                using var source=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.Read);
                var sourceHash=await PhotoDocument.HashAsync(path,operation!.Token);
                result = await Task.Run(()=>MetadataXmp.ImportAsync(Tool(),path,operation!.Token));
                foreach(var doc in frozen)await doc.EnsureUnchangedAsync(operation!.Token);
                if(await PhotoDocument.HashAsync(path,operation!.Token)!=sourceHash||selected.Select((row,i)=>row.Document.DraftRevision!=frozen[i].DraftRevision).Any(changed=>changed))throw new IOException(L10n.Text("XMP来源或目标草稿已改变，编辑区保持。"));
            }
            finally { EndOperation(); }
            if(path != XmpPath.Text || !Selected.SequenceEqual(selected))throw new InvalidOperationException(L10n.Text("路径或选择已改变，请重新载入。"));
            FillEditor(result.Changes);
            var conflicts=selected.Sum(row=>result.Changes.Count(field=>row.Document.Value(field.Key).Length>0&&row.Document.Value(field.Key)!=field.Value));
            XmpPreview.Text = L10n.Format("目标{0}张；{1}个已有字段值冲突，应用前核对替换；缺失字段保持。\n",selected.Length,conflicts)+string.Join("\n",result.Changes.Select(field=>field.Key+" → "+field.Value))+
                (result.IgnoredTags.Count == 0 ? "" : L10n.Text("\n未导入字段：")+string.Join("、",result.IgnoredTags));
            if(XmpPreview.Text.Length > 65536)XmpPreview.Text = XmpPreview.Text[..65536]+L10n.Text("\n显示已截短；编辑区包含全部已验证字段。");
            Status.Text = L10n.Message(L10n.Text("XMP已载入编辑区，缺失字段保持；请核对并加入草稿，尚未写照片。"));
        }
        catch(OperationCanceledException){Status.Text=L10n.Message(L10n.Text("XMP载入已取消，编辑区未改变。"));}
        catch(Exception error){Status.Text=L10n.Message(L10n.Text("XMP未载入：")+L10n.Message(error.Message));}
    }
    private void ExportXmp(object sender,RoutedEventArgs e)=>ExportXmpSnapshot(true);
    private void ExportDiskXmp(object sender,RoutedEventArgs e)=>ExportXmpSnapshot(false);
    private async void ExportXmpSnapshot(bool includeDraft)
    {
        if(busy || renameRecoveryRequired)return;
        try
        {
            if(Selected.Length != 1)throw new InvalidOperationException(L10n.Text("完整XMP导出请选择一个文件。"));
            if(Fields.Any(field=>field.Apply.IsChecked == true))throw new InvalidOperationException(L10n.Text("请先将输入加入草稿，再导出。"));
            var photo = Selected[0].Document.BatchSnapshot();
            var dialog = new SaveFileDialog { Title=includeDraft?L10n.Text("导出含草稿XMP（不覆盖）"):L10n.Text("导出磁盘XMP快照（不含草稿，不覆盖）"),Filter="XMP|*.xmp",DefaultExt=".xmp",FileName=Path.GetFileNameWithoutExtension(photo.FilePath)+".xmp",OverwritePrompt=false };
            if(dialog.ShowDialog(this)!=true)return;
            RequireExchangeOutput(dialog.FileName);
            BeginOperation();
            try { await Task.Run(()=>includeDraft?MetadataXmp.ExportAsync(Tool(),photo,dialog.FileName,operation!.Token):MetadataXmp.ExportDiskAsync(Tool(),photo,dialog.FileName,operation!.Token)); }
            finally { EndOperation(); }
            Status.Text=L10n.Message(includeDraft?L10n.Text("含草稿XMP已导出；原文件和会话草稿保留。"):L10n.Text("磁盘XMP快照已导出，不含未保存草稿；原文件和会话草稿保留。"));
        }
        catch(OperationCanceledException){Status.Text=L10n.Message(L10n.Text("XMP导出已取消，未交付文件。"));}
        catch(Exception error){Status.Text=L10n.Message(L10n.Text("XMP未导出：")+L10n.Message(error.Message));}
    }

    private CancellationTokenSource? dateRequest;
    private int dateRevision,datePending;
    private void InvalidateDates() { dateRevision++;dateRequest?.Cancel(); }
    private void DatePlanChanged(object sender,RoutedEventArgs e) {
        InvalidateDates();if(DateFilenameOptions is null)return;
        DateShiftOptions.Visibility=DateMode.SelectedIndex==0?Visibility.Visible:Visibility.Collapsed;
        DateReplaceOptions.Visibility=DateMode.SelectedIndex==2?Visibility.Visible:Visibility.Collapsed;
        DateStartOptions.Visibility=DateMode.SelectedIndex is 1 or 3?Visibility.Visible:Visibility.Collapsed;
        DateSequenceOptions.Visibility=DateMode.SelectedIndex==1?Visibility.Visible:Visibility.Collapsed;
        DateDistributionOptions.Visibility=DateMode.SelectedIndex==3?Visibility.Visible:Visibility.Collapsed;
        DateFilenameOptions.Visibility=DateMode.SelectedIndex==4?Visibility.Visible:Visibility.Collapsed;
    }
    private static string DateFailureText(Exception error)=>error is OperationCanceledException ? "已取消，草稿未改变。" : error is DateFailure failure ? failure.Code switch {
        "canceled"=>"已取消，草稿未改变。", "timeout"=>"日期计算超时，草稿未改变。",
        "startFailed" or "dependencyMissing"=>"日期宿主或运行库不可用，请按Windows构建说明检查；未回退旧算法。",
        "staleRevision"=>"状态已改变，请重新应用。", _=>"日期协议或进程失败："+failure.Code
    }:error.Message;
    private void CsvChanged(object sender,TextChangedEventArgs e)=>InvalidateDates();
    private void ChooseCsv(object sender, RoutedEventArgs e)
    {
        if (busy) return;
        var dialog = new OpenFileDialog { Title = L10n.Text("选择PhotoTrail回导CSV"), Filter = "CSV|*.csv", CheckFileExists = true };
        if (dialog.ShowDialog(this) == true) CsvPath.Text = dialog.FileName;
    }
    private void ExportRoundtripCsv(object sender, RoutedEventArgs e) => ExportCsv(false);
    private void ExportDisplayCsv(object sender, RoutedEventArgs e) => ExportCsv(true);
    private async void ExportCsv(bool displayOnly)
    {
        if (busy || renameRecoveryRequired) return;
        try
        {
            if (InspectorHasInput()) throw new InvalidOperationException(L10n.Text("请先将输入加入草稿。"));
            var selection=Selected;var frozen=selection.Select(r=>r.Document.BatchSnapshot()).ToArray();
            var text = MetadataCsv.Export(MetadataCsv.Snapshot(frozen), displayOnly);
            var dialog = new SaveFileDialog { Title = L10n.Text("导出CSV（不覆盖）"), Filter = "CSV|*.csv", DefaultExt = ".csv", FileName = displayOnly ? "PhotoTrail-display.csv" : "PhotoTrail.csv", OverwritePrompt = false };
            if (dialog.ShowDialog(this) != true) return;
            RequireExchangeOutput(dialog.FileName);
            BeginOperation();var guards=new List<FileStream>();
            try
            {
                foreach(var path in frozen.SelectMany(d=>d.SidecarPath is {} sidecar?new[]{d.FilePath,sidecar}:new[]{d.FilePath}).Distinct(StringComparer.OrdinalIgnoreCase))guards.Add(new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.Read));
                foreach(var doc in frozen)await doc.EnsureUnchangedAsync(operation!.Token);
                if(selection.Select((row,index)=>photos.Contains(row)&&row.Document.DraftRevision==frozen[index].DraftRevision).Any(ok=>!ok))throw new IOException(L10n.Text("CSV冻结选择或草稿已改变。"));
                await Task.Run(()=>MetadataCsv.WriteNew(dialog.FileName,text,operation!.Token));
                Status.Text=L10n.Message(L10n.Format("CSV已导出全部冻结{0}张；未修改照片。",frozen.Length));
            }
            finally{foreach(var guard in guards)guard.Dispose();EndOperation();}
        }
        catch (Exception error) { Status.Text = L10n.Message(L10n.Text("CSV未导出：") + L10n.Message(error.Message)); }
    }
    private void UndoDraft(object sender, RoutedEventArgs e)
    {
        if(busy||renameRecoveryRequired)return;lastApply=null;
        foreach (var row in Selected) row.Document.ClearDraft();
        RefreshPhotoRows(); RefreshSelection(); Status.Text = L10n.Message(L10n.Text("所选全部草稿已清空。原文件未修改。"));
        RefreshMatchTime(); ClearMatchMarker(); _ = PostPhotosAsync();
    }
    private void ChooseOutput(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFolderDialog { Title = L10n.Text("选择保存副本的文件夹") };
        if (dialog.ShowDialog(this) == true) OutputFolder.Text = dialog.FolderName;
    }
    private void SaveCopies(object sender, RoutedEventArgs e)=>M9RequestSave();
    private void ShowFailures(List<string> failures)
    {
        if (failures.Count > 0) MessageBox.Show(this, string.Join("\n", failures), L10n.Text("任务结果"), MessageBoxButton.OK, MessageBoxImage.Warning);
    }
    private void BeginOperation()
    {
        InvalidateDates();
        InvalidateBatchTrack();busy = true;if(importQueue is not null)importQueue.Paused=true;PhotoStrip.IsEnabled=false;RefreshTrackControls(); operation?.Dispose(); operation = new();
        PhotoSearch.IsEnabled = PhotoFilter.IsEnabled = PhotoSort.IsEnabled = false;
        ReadButton.IsEnabled = FolderButton.IsEnabled = OutputButton.IsEnabled = OutputFolder.IsEnabled = Photos.IsEnabled = false;
        TrackReadButton.IsEnabled = TrackList.IsEnabled = TrackRemoveButton.IsEnabled = MatchButton.IsEnabled = MapRetryButton.IsEnabled = false;
        RefreshSelection();
    }
    private void EndOperation()
    {
        busy = false;if(importQueue is not null)importQueue.Paused=importPaused;PhotoStrip.IsEnabled=true;
        PhotoSearch.IsEnabled = PhotoFilter.IsEnabled = PhotoSort.IsEnabled = true;
        ReadButton.IsEnabled = FolderButton.IsEnabled = !importRunning;OutputButton.IsEnabled = OutputFolder.IsEnabled = Photos.IsEnabled = true;
        TrackReadButton.IsEnabled = TrackList.IsEnabled = TrackRemoveButton.IsEnabled = MatchButton.IsEnabled = true; MapRetryButton.IsEnabled = !mapInitializing;
        RefreshSelection();RefreshTrackControls();
    }
    private void CancelRead(object sender, RoutedEventArgs e) { batchTrackCancelTicks=System.Diagnostics.Stopwatch.GetTimestamp();InvalidateBatchTrack(); InvalidateTrackAdjustment();InvalidateDates();dependencyCheck?.Cancel();importCancellation?.Cancel(); operation?.Cancel(); Status.Text=L10n.Message(importRunning?L10n.Text("正在取消导入；已接纳照片与原草稿保留。"):busy?L10n.Text("正在取消任务…"):L10n.Text("应用已取消或失效，草稿未改变。")); }
    private void WindowClosing(object? sender, CancelEventArgs e)
    {
        if (confirmingEditorDiscard) { e.Cancel = true; return; }
        if(uiReady&&settingsWindow is not null&&!DiscardTrackPreferenceInput()){e.Cancel=true;return;}
        if(photoGpxJoining){operation?.Cancel();e.Cancel=true;Status.Text=L10n.Message(L10n.Text("正在结束生成GPX加入任务；安全结束后可关闭。"));return;}
        if(trackWorkspacePending>0){e.Cancel=true;Status.Text=L10n.Message(L10n.Text("正在保存轨迹工作区；结束后可关闭。"));return;}
        if(importRunning){importCancellation?.Cancel();e.Cancel=true;Status.Text=L10n.Message(L10n.Text("正在取消导入；安全结束后可关闭。"));return;}
        if(batchTrackRequest is not null){batchTrackRequest.Cancel();e.Cancel=true;Status.Text=L10n.Message(L10n.Text("正在取消匹配任务；结束后可关闭。"));return;}
        if(datePending>0){InvalidateDates();e.Cancel=true;Status.Text=L10n.Message(L10n.Text("正在取消日期任务；结束后可关闭。"));return;}
        if (checkingEnvironment) { dependencyCheck?.Cancel(); e.Cancel = true; DependencyStatus.Text = L10n.Message(L10n.Text("正在取消环境检查；结束后可关闭。")); return; }
        if (busy) { operation?.Cancel(); e.Cancel = true; Status.Text = L10n.Message(L10n.Text("正在取消任务；结束后可关闭。")); return; }
        if(m3Ready&&RenameSchemeDirty){
            try{if(ResolveSchemeEdits()==MessageBoxResult.Cancel){e.Cancel=true;return;}}
            catch(Exception error){e.Cancel=true;RenameStatus.Text=L10n.Message(M3("CloseSchemeFailed")+L10n.Message(error.Message));return;}
        }
        if(presetEditorDirty||PresetChainDirty||invalidWorkflowCards.Count>0||dateEditorHasInput?.Invoke()==true){
            if(MessageBox.Show(this,WText("ExitInput"),"PhotoTrail",MessageBoxButton.YesNo,MessageBoxImage.Question,MessageBoxResult.No)!=MessageBoxResult.Yes){e.Cancel=true;return;}
        }
        if (photos.Any(p => p.Document.Draft.Count > 0) || removedPhotos.Any(batch=>batch.Rows.Any(item=>item.Row.Document.Draft.Count>0)) || InspectorHasInput())
            e.Cancel = MessageBox.Show(this, L10n.Text("存在未撤销的草稿或未应用输入。放弃并退出？保存的副本仍保留。"), "PhotoTrail", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) != MessageBoxResult.Yes;
    }
    private void WindowClosed(object? sender, EventArgs e) { CloseRecoverySession();if(uiReady)SaveUi(ui with{LastWorkspace=Math.Clamp(WorkspaceTabs.SelectedIndex,0,2)}); renameDateValidation?.Cancel(); trackMatchRevision++;InvalidateTrackAdjustment(); photoPreviewRequest?.Cancel(); photoPreviewRevision++; PhotoPreviewImage.Source = null; dependencyCheck?.Cancel(); operation?.Cancel(); renameRevision++; SuspendMap(); GoogleKeyInput.Clear(); MapView.Dispose(); }
    private void MapSelected(object sender, SelectionChangedEventArgs e)
    {
        if (ReferenceEquals(e.Source, WorkspaceTabs) && IsLoaded) RefreshM1Shell();
        if (ReferenceEquals(e.Source, WorkspaceTabs) && IsLoaded && WorkspaceTabs.SelectedIndex == 1)
            MapLoaded(sender, e);
    }
    private void SuspendMap()
    {
        if(currentPreview is not null&&ReferenceEquals(currentPreview,serviceQueryPoint))ClearMatchMarker();ClearPlacePreview();mapViewEpoch++; mapReady = false; mapRevision++; photoRevision++;
        mapUpdate?.Cancel(); photoMapUpdate?.Cancel();
    }
    private void RetryMap(object sender, RoutedEventArgs e)
    {
        if (busy || mapInitializing) return;
        SuspendMap();
        Status.Text = L10n.Message(L10n.Text("正在重载地图；照片、轨迹和草稿保留。"));
        try
        {
            if (mapNeedsReplacement)
            {
                var previous = MapView; var parent = (Panel)previous.Parent; var index = parent.Children.IndexOf(previous);
                previous.Dispose(); parent.Children.RemoveAt(index); UnregisterName("MapView");
                MapView = new Microsoft.Web.WebView2.Wpf.WebView2 { Name = "MapView" };
                RegisterName("MapView", MapView); MapView.Loaded += MapLoaded;
                mapStarted = mapConfigured = mapNeedsReplacement = false;
                parent.Children.Insert(index, MapView);
            }
            if (mapConfigured) MapView.CoreWebView2.Navigate(currentMapPage);
            else { mapStarted = false; MapLoaded(sender, e); }
        }
        catch (Exception error) { Status.Text = L10n.Message(L10n.Text("地图重载失败：") + L10n.Message(error.Message)); }
    }
    private async void MapLoaded(object sender, RoutedEventArgs e)
    {
        if (mapStarted || mapNeedsReplacement || WorkspaceTabs.SelectedIndex != 1) return;
        mapStarted = mapInitializing = true; MapRetryButton.IsEnabled = false;
        try
        {
            var cache = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PhotoTrail", "WindowsValidation", "WebView2");
            // WaitAsync does not cancel native startup; a timed-out control must be replaced on retry.
            var environment = await CoreWebView2Environment.CreateAsync(userDataFolder: cache).WaitAsync(TimeSpan.FromSeconds(15));
            await MapView.EnsureCoreWebView2Async(environment).WaitAsync(TimeSpan.FromSeconds(15));
            if (!IsLoaded) return;
            if (!mapConfigured)
            {
                MapView.CoreWebView2.SetVirtualHostNameToFolderMapping("phototrail.local", Path.Combine(AppContext.BaseDirectory, "Web"), CoreWebView2HostResourceAccessKind.DenyCors);
                MapView.CoreWebView2.Settings.AreDefaultContextMenusEnabled = false;
                MapView.CoreWebView2.Settings.AreDevToolsEnabled = false;
                MapView.CoreWebView2.Settings.AreHostObjectsAllowed = false;
                var mapLabels = new Dictionary<string,string>{
                    ["loading"]=L10n.Text("正在加载地图；选点只作预览。"),
                    ["ready"]=L10n.Text("点击地图预览坐标，照片不会自动保存。"),
                    ["error"]=L10n.Text("地图加载失败，请检查网络后点击“重载地图”；照片读取仍可使用。"),
                    ["preview"]=L10n.Text("位置预览；可拖动标记，加入GPS草稿后另存副本。"),
                    ["track"]=L10n.Text("轨迹：{0}。图层留在本机，匹配只作预览。"),
                    ["noTrack"]=L10n.Text("未选择轨迹；点击地图只作预览。"),
                    ["googleLoading"]=L10n.Text("等待本机Google配置；不会自动查询地址。"),
                    ["googleError"]=L10n.Text("Google地图不可用，请检查密钥、API权限、计费和网络，或切回默认地图。"),
                    ["googleReady"]=L10n.Text("Google Maps：选点/拖动只作预览，地址查询须显式点击。")};
                await MapView.CoreWebView2.AddScriptToExecuteOnDocumentCreatedAsync("window.photoTrailLabels="+JsonSerializer.Serialize(mapLabels)+";document.addEventListener('DOMContentLoaded',()=>{document.documentElement.lang="+JsonSerializer.Serialize(L10n.Language)+";},{once:true});");
                MapView.CoreWebView2.NavigationStarting += (_, args) =>
                {
                    args.Cancel = args.Uri != currentMapPage;
                    if (!args.Cancel) SuspendMap();
                };
                MapView.CoreWebView2.NewWindowRequested += (_, args) => args.Handled = true;
                var configuredView = MapView;
                MapView.CoreWebView2.ProcessFailed += (_, args) =>
                {
                    var kind = args.ProcessFailedKind;
                    if (kind is not (CoreWebView2ProcessFailedKind.BrowserProcessExited or CoreWebView2ProcessFailedKind.RenderProcessExited or CoreWebView2ProcessFailedKind.RenderProcessUnresponsive)) return;
                    // Recreating a browser-closed control is required; do it after this callback returns.
                    Dispatcher.BeginInvoke(new Action(() =>
                    {
                        if (!IsLoaded || !ReferenceEquals(configuredView, MapView)) return;
                        SuspendMap(); mapNeedsReplacement |= kind == CoreWebView2ProcessFailedKind.BrowserProcessExited;
                        if (!busy) Status.Text = L10n.Message(L10n.Text("地图进程异常；点击重载地图恢复。照片、轨迹和草稿保留。"));
                    }));
                };
                MapView.CoreWebView2.WebMessageReceived += (_, args) =>
                {
                    if (args.Source != currentMapPage) return;
                    if(ReceiveMapWorkspace(args.Source,args.WebMessageAsJson))return;
                    if (MapMessage.IsGoogleBootstrap(args.Source, args.WebMessageAsJson))
                    {
                        try
                        {
                            var key = GoogleKeyStore.Load(GoogleKeyStore.DefaultPath) ?? throw new InvalidOperationException();
                            MapView.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(new { type = "initialize", key }));
                        }
                        catch (Exception) { if (!busy) Status.Text = L10n.Message(L10n.Text("Google密钥不可读取；请重新保存或切回默认地图。")); }
                        return;
                    }
                    if (MapPlace.TryRead(args.Source, args.WebMessageAsJson, out var place) && (placeQuery.Length==0?place!.Matches(placeRequest, currentPreview):place!.MatchesQuery(placeRequest,placeQuery)) && placePending)
                    {
                        placePending = false;
                        PlacePreview.Text = place.Status == "OK" ? L10n.Text("Google Maps · 地区预览：") + place.Summary : L10n.Text("Google Maps查询未得到地区：") + place.Status + L10n.Text("。未改照片。");
                        if(place.Query is not null&&place.Status=="OK"){InvalidateBatchTrack();currentPreview=place.Point;serviceQueryPoint=currentPreview;previewAltitude=null;previewMethod="MANUAL";clipboardGpsPreview=false;UpdateGpsButton();PostPreview();}
                        return;
                    }
                    if (MapMessage.IsError(args.Source, args.WebMessageAsJson))
                    {
                        if (!busy) Status.Text = L10n.Message(L10n.Text("地图加载失败；检查网络后点击重载地图。照片和草稿保留。"));
                        return;
                    }
                    if (MapMessage.IsReady(args.Source, args.WebMessageAsJson)) { mapReady = true;PostMapSettings(true); _ = PostTrackAsync(mapWorkspace?.State.OpenView is null&&!userMapMoved); _ = PostPhotosAsync();if(mapWorkspace?.State.StartWithDevice==true)LocateDevice(this,new RoutedEventArgs()); }
                    if (busy || !mapReady) return;
                    if (MapMessage.TryPhoto(args.Source, args.WebMessageAsJson, out var id, out var revision) && revision == mapPhotoRevision && id < photos.Count)
                    {
                        if (!DiscardEditor()) return;
                        fillingEditor = true;
                        foreach (var (_, apply, _) in Fields) apply.IsChecked = false;
                        Photos.SelectedItems.Clear(); fillingEditor = false; Photos.SelectedItem = photos[id];
                    }
                    if (MapMessage.IsReady(args.Source, args.WebMessageAsJson)) Status.Text = L10n.Message(currentMapPage == MapMessage.GooglePage ? L10n.Text("Google地图已加载；查询会产生Google请求。") : L10n.Text("默认地图已加载；点击地图只作坐标预览。"));
                    if (MapMessage.TryPoint(args.Source, args.WebMessageAsJson, out var point)) { InvalidateBatchTrack(); ClearPlacePreview(); clipboardGpsPreview = false; currentPreview = point; previewAltitude = null; previewMethod = "MANUAL"; UpdateGpsButton(); MatchResult.Text = L10n.Message(L10n.Format("手动位置预览：{0:F6}, {1:F6}。仅预览，未加入GPS草稿；海拔未知。",point!.Latitude,point.Longitude)); Status.Text = L10n.Message(L10n.Text("手动位置已更新；尚未写入照片。"));M9MapEdit(args.Source,args.WebMessageAsJson); }
                };
                mapConfigured = true;
            }
            MapView.CoreWebView2.Navigate(currentMapPage);
        }
        catch (TimeoutException)
        {
            mapStarted = false; mapNeedsReplacement = true;
            if (!busy) Status.Text = L10n.Message(L10n.Text("地图初始化超时；点击重载地图重新创建地图控件。照片、轨迹和草稿保留。"));
        }
        catch (WebView2RuntimeNotFoundException)
        { if (!busy) Status.Text = L10n.Message(L10n.Text("地图暂不可用：未找到WebView2 Runtime，请安装Microsoft Edge WebView2 Runtime后重试；元数据仍可使用。")); mapStarted = false; }
        catch (Exception error) { if (!busy) Status.Text = L10n.Message(L10n.Text("地图暂不可用：") + L10n.Message(error.Message)); mapStarted = false; }
        finally { mapInitializing = false; MapRetryButton.IsEnabled = !busy; }
    }
    private sealed class TrackRow(TrackSnapshot snapshot) : INotifyPropertyChanged {
        public event PropertyChangedEventHandler? PropertyChanged;
        void Changed()=>PropertyChanged?.Invoke(this,new PropertyChangedEventArgs(""));
        TrackSnapshot source=snapshot;
        public TrackSnapshot Snapshot {get=>source;set{source=value;Changed();}}
        public string Path=>Snapshot.Path;
        public TrackData Data=>Snapshot.Data;
        public TrackData? Undo {get;set;}
        public string? MapPayload {get;set;}
        bool unavailable,visible=true;
        public bool SourceUnavailable {get=>unavailable;set{unavailable=value;Changed();}}
        public bool Visible {get=>visible;set{visible=value;Changed();}}
        public string Name=>System.IO.Path.GetFileName(Path);
        public string Summary {
            get {string Label(string key)=>Application.Current?.MainWindow?.TryFindResource("M4."+key)as string??key;var points=Data.Segments.SelectMany(s=>s).ToArray();var times=points.Where(p=>p.Time is not null).Select(p=>p.Time!.Value).ToArray();return (SourceUnavailable?Label("SourceLost"):times.Length>0?Label("Ready"):Label("Geometry"))+"\n"+string.Format(System.Globalization.CultureInfo.CurrentCulture,Label("Points"),Data.Segments.Count,points.Length)+(times.Length==0?"":"\n"+times.Min().ToString("yyyy-MM-dd HH:mm:ss zzz")+" – "+times.Max().ToString("HH:mm:ss zzz"));}
        }
    }
    private class PhotoRow(PhotoDocument Document) : INotifyPropertyChanged
    {
        public PhotoDocument Document {get;}=Document;
        public FileIdentity? PhysicalIdentity {get;init;}
        public PhotoRow WithDocument(PhotoDocument document)=>new(document){Imported=Imported,PairEligible=PairEligible,DisplayGroup=DisplayGroup,PairStatus=PairStatus,PhysicalIdentity=ImportSource.Read(document.FilePath).Identity};
        public event PropertyChangedEventHandler? PropertyChanged;
        public void NotifyChanged()=>PropertyChanged?.Invoke(this,new PropertyChangedEventArgs(""));
        public bool PairEligible {get;init;}
        public PhotoDisplayGroup DisplayGroup {get;set;}=new(Interlocked.Read(ref nextPhotoOrder)+1,"");
        public string PairStatus {get;set;}="独立来源";
        public long Imported {get;init;}=Interlocked.Increment(ref nextPhotoOrder);
        public (long Seconds,int Nanoseconds)? Captured {
            get=>Document.VerifiedCaptureDate?.SortProjection;
        }
        public string Name => Path.GetFileName(Document.FilePath);
        public string StateKey => Document.InspectionError.Length>0?"ReadFailed":Document.Draft.Count>0?"Draft":!Document.CanStage?"ReadOnly":"Read";
        public string ReadState => M1Label(StateKey);
        public string StateGlyph => StateKey switch { "ReadFailed" => "\uE7BA", "Draft" => "\uE70F", "ReadOnly" => "\uE72E", _ => "\uE73E" };
        public string OriginalTagCount => Document.Inspection is null?L10n.Text("未知"):Document.Inspection.Count(v=>v.Counted).ToString();
        public int DraftCount => MetadataInspector.PendingFields(Document);
        public string Summary => Document.FileType+" · "+L10n.Text(Document.SidecarPath is null?"内嵌":"XMP旁车")+" · "+L10n.Text("原标签")+OriginalTagCount+(Document.InspectionError.Length>0?L10n.Text("（过期/失败）"):"")+" · "+(Document.Draft.Count>0?L10n.Format("{0}项草稿",MetadataInspector.PendingFields(Document)):L10n.Text("原始值"));
    }
    private static long nextPhotoOrder;
}
