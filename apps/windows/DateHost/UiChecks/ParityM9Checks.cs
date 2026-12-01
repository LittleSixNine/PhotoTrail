using System.Globalization;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using PhotoTrail.Windows;

static partial class Program
{
 static async Task M9Checks(){
  await ImportDone();var tool=(ExifToolClient)M3Call("Tool")!;var photos=Control<ListBox>("Photos");var docs=photos.Items.Cast<object>().Select(Doc).ToArray();Check(docs.Length==3,"M9-three-qualified-synthetic-JPEG");var hashes=docs.ToDictionary(d=>d.FilePath,d=>d.SourceHash);var initialZone=docs[0].SessionZoneId;
  var originals=docs.Select(d=>d.Value(d.MainDateTag)).ToArray();
  string[] texts=["2024:01:01 23:00:00.123456-05:00","2024:01:01 23:00:00.123456","2024:11:03 01:30:00","2024:03:10 02:30:00","2024:01:01 23:00:00.123456789"];
  var dates=await VerifiedPhotoDate.InspectAsync(texts);DateTimeOffset? Time(int index,string zone,out string reason)=>SessionTime.Instant(dates[texts[index]],zone,out reason);
  Check(Time(0,"Asia/Shanghai",out _)==DateTimeOffset.Parse("2024-01-02T04:00:00.123456Z",CultureInfo.InvariantCulture),"M9-explicit-offset-takes-priority-over-session-zone-cross-day");
  Check(Time(1,"Asia/Shanghai",out _)==DateTimeOffset.Parse("2024-01-01T15:00:00.123456Z",CultureInfo.InvariantCulture)&&Time(1,"America/New_York",out _)==DateTimeOffset.Parse("2024-01-02T04:00:00.123456Z",CultureInfo.InvariantCulture),"M9-wall-clock-session-interpretation-preserves-subseconds");
  Check(Time(2,"America/New_York",out var ambiguous)is null&&ambiguous.Contains("重复",StringComparison.Ordinal),"M9-DST-repeated-wall-time-refused");Check(Time(3,"America/New_York",out var missing)is null&&missing.Contains("不存在",StringComparison.Ordinal),"M9-DST-nonexistent-wall-time-refused");
  Check(Time(1,"Not/A_Real_Zone",out _)is null&&Time(4,"UTC",out _)is null&&SessionTime.Instant(null,"UTC",out _)is null,"M9-invalid-zone-missing-date-sub100ns-are-not-guessed");
  var ui=(UiPreference)Field("ui")!;M3Call("SaveUi",ui with{CameraTimeZone="UTC"});Check(docs.All(d=>d.SessionZoneId==initialZone),"M9-new-session-preference-does-not-reinterpret-current-documents");M3Call("SaveUi",ui);
  var previousGpx=await PhotoGpxPlan.CreateAsync(docs);M3Call("M9SetSessionZone","America/New_York");bool stale=false;try{previousGpx.Require(docs);}catch(IOException){stale=true;}Check(stale&&docs.Select((d,i)=>d.Value(d.MainDateTag)==originals[i]).All(x=>x),"M9-current-batch-zone-invalidates-old-GPX-without-metadata-write");
  M3Call("M9SetSessionZone","Asia/Shanghai");
  photos.SelectedItems.Clear();photos.SelectedItem=photos.Items[2];
  Action("RemovePhotos");
  M3Call("M9SetSessionZone","UTC");
  Action("UndoRemovePhotos");await RemoveSettled();
  Check(photos.Items.Count==3 && docs.All(d=>d.SessionZoneId=="UTC"),"undo-remove-uses-current-camera-zone");
  var trackPath=Path.Combine(folder,"quick-match.gpx");
  File.WriteAllText(trackPath,"<gpx version='1.1'><trk><trkseg><trkpt lat='45' lon='7'><time>2024-04-01T11:59:00Z</time></trkpt><trkpt lat='47' lon='9'><time>2024-04-01T12:01:00Z</time></trkpt></trkseg></trk></gpx>");
  await (Task)M3Call("ImportTracksAsync",new[]{trackPath},false)!;await TrackWait();
  await docs[2].SetDraftAsync(new Dictionary<string,string>{{docs[2].MainDateTag,"2024:04:01 12:00:00"}});
  Control<TabControl>("WorkspaceTabs").SelectedIndex=1;
  Action("M4SelectTrackTimes");await TrackWait();
  Check(photos.SelectedItems.Count==1 && ReferenceEquals(Doc(photos.SelectedItem),docs[2]),"time-select-uses-camera-zone-on-wall-clock");
  photos.SelectAll();await Responsive();
  var preview=(PhotoThumbnail)Field("m4Preview")!;
  foreach(var (count,expected) in new[]{(1,0),(2,1),(3,2),(10,7)})
  {
   preview.ShowSelectionCount(count);
   Check(((Grid)preview.Children[0]).Children.Cast<UIElement>().Count(p=>p.Visibility==Visibility.Visible)==expected,"preview-layer-count-"+count);
  }
  preview.ShowSelectionCount(photos.SelectedItems.Count);
  var sidebar=(ScrollViewer)Field("m4Sidebar")!;
  window.UpdateLayout();
  var bitmap=new System.Windows.Media.Imaging.RenderTargetBitmap((int)Math.Ceiling(sidebar.ActualWidth),(int)Math.Ceiling(sidebar.ActualHeight),96,96,PixelFormats.Pbgra32);
  bitmap.Render(sidebar);
  var png=new System.Windows.Media.Imaging.PngBitmapEncoder();png.Frames.Add(System.Windows.Media.Imaging.BitmapFrame.Create(bitmap));
  using(var stream=File.Create(Path.Combine(folder,"map-sidebar.png")))png.Save(stream);
  var existing=docs.Take(2).Select(d=>d.Position()).ToArray();
  Control<CheckBox>("BatchOverwrite").IsChecked=true;
  var fill=(Button)Field("fillMissingLocations")!;
  Check(fill.IsEnabled,"fill-missing-available-with-manual-selection");
  fill.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
  for(int i=0;i<400 && (docs[2].Position() is null || Control<CheckBox>("BatchOverwrite").IsChecked!=true);i++)await Task.Delay(25);
  await TrackWait();
  Check(docs[2].Position() is {Longitude:8,Latitude:46} && docs.Take(2).Select(d=>d.Position()).SequenceEqual(existing),"fill-missing-interpolates-and-keeps-existing-gps / "+TrackBatchStatus);
  Check(Control<CheckBox>("BatchOverwrite").IsChecked==true,"quick-fill-preserves-advanced-overwrite-preference");
  Action("UndoLastApply");
  Check(docs[2].Position() is null && docs[2].Value(docs[2].MainDateTag).StartsWith("2024:04:01"),"undo-quick-fill-keeps-prior-date-draft");
  photos.SelectedItems.Clear();photos.SelectedItem=photos.Items[2];
  docs[2].SetDraft(PhotoDocument.PositionChanges(new(8,46),null,"GPS"));
  M3Call("RefreshM4Map");
  var star=(Button)Field("favoriteStar")!;
  Check(star.IsEnabled && (string)star.Content=="☆","GPX-draft-position-can-be-favorited");
  var edit=window.Dispatcher.BeginInvoke(()=>{
   var dialog=window.OwnedWindows.Cast<Window>().Single(w=>w.IsVisible);
   try
   {
    Check(Control<TextBox>("FavoriteLongitude").Text=="8" && Control<TextBox>("FavoriteLatitude").Text=="46","star-prefills-exact-coordinates");
    Input("FavoriteName","Trail crossing");
    var save=M2Children(dialog).OfType<Button>().Single(b=>AutomationProperties.GetAutomationId(b)=="M4FavoriteSave");
    save.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
   }finally{dialog.Close();}
  });
  star.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));await edit;
  Check((string)star.Content=="★" && MapWorkspace.Read(MapWorkspace.DefaultPath).State.Favorites.Any(f=>f.Name=="Trail crossing" && f.Point==new MapPoint(8,46)),"star-saves-named-point-to-local-favorites");
  star.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
  Check((string)star.Content=="☆" && !MapWorkspace.Read(MapWorkspace.DefaultPath).State.Favorites.Any(f=>f.Name=="Trail crossing") && docs[2].Position()==new MapPoint(8,46),"star-removes-favorite-without-changing-photo-draft");
  docs[2].ClearDraft();M3Call("M9SetSessionZone","Asia/Shanghai");Control<TabControl>("WorkspaceTabs").SelectedIndex=0;
  docs[0].SetDraft(new Dictionary<string,string>{{"XMP-dc:Title","M9 metadata zero"}});docs[0].SetDraft(PhotoDocument.PositionChanges(new(11,51),null,"MANUAL"));
  docs[1].SetDraft(new Dictionary<string,string>{{"XMP-dc:Description","M9 metadata one"}});docs[1].SetDraft(PhotoDocument.PositionChanges(new(12,52),null,"MANUAL"));
  docs[2].SetDraft(new Dictionary<string,string>{{"XMP-photoshop:City","M9 manual missing region"}});docs[2].MarkMapDraft(["XMP-photoshop:City"]);
  var snapshots=docs.Select(d=>new Dictionary<string,string>(d.Draft)).ToArray();photos.SelectedItems.Clear();photos.SelectedItem=photos.Items[0];Control<TextBox>("PhotoSearch").Text="01-Synthetic";await Responsive();
  M3Call("SaveUi",ui with{SaveCurrentPage=false,SkipSaveScopePrompt=true});M3Call("M9RefreshSave");Check(Control<Button>("SaveButton").IsEnabled,"M9-global-save-enabled-with-hidden-unselected-pending-targets");photos.SelectedItems.Clear();await Responsive();Check(Control<Button>("SaveButton").IsEnabled,"M9-global-save-enabled-with-no-selection");
  foreach(var id in new[]{"M9ScopeCancel","M9ScopeCurrent"}){
   Exception? promptError=null;var visit=window.Dispatcher.BeginInvoke(async()=>{Window? dialog=null;try{dialog=window.OwnedWindows.Cast<Window>().Single(w=>M2Children(w).OfType<Button>().Any(b=>AutomationProperties.GetAutomationId(b)==id));await PauseEvidence(id);M2Children(dialog).OfType<Button>().Single(b=>AutomationProperties.GetAutomationId(b)==id).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));}catch(Exception error){promptError=error;dialog?.Close();}});
   var answer=(int)M3Call("M9ConfirmSaveScope")!;await visit;if(promptError is not null)throw promptError;
   Check(answer==(id=="M9ScopeCancel"?0:2)&&Field("preparedSave")is null&&docs.Select((d,i)=>d.Draft.Count==snapshots[i].Count).All(x=>x),"M9-real-scope-prompt-cancel-or-change-only-no-write-no-draft-loss-"+id);
  }
  if(Environment.GetEnvironmentVariable("PHOTOTRAIL_EVIDENCE_STEPS")is not null){M3Call("M1OpenSettings",window,new RoutedEventArgs());Control<TabControl>("SettingsPages").SelectedIndex=3;await PauseEvidence("scope-current-page-preference");((Window)Field("settingsWindow")!).Close();}
  Check(UiPreference.Read(UiPreference.PathForSettings(Environment.GetEnvironmentVariable("PHOTOTRAIL_SETTINGS_FILE")!)).SaveCurrentPage,"M9-scope-choice-persisted-without-executing");Check(((ComboBox)Field("saveScopeChoice")!).SelectedIndex==1,"M9-reminder-current-page-updates-existing-settings-control");M3Call("SaveUi",ui with{SaveCurrentPage=false,SkipSaveScopePrompt=true});Check(((ComboBox)Field("saveScopeChoice")!).SelectedIndex==0&&((CheckBox)Field("skipScopeChoice")!).IsChecked==true,"M9-reminder-preferences-and-settings-remain-synchronized");
  foreach(var scope in new[]{SaveScope.All,SaveScope.Metadata,SaveScope.Map}){
   var output=Path.Combine(folder,"scoped-"+scope);Directory.CreateDirectory(output);var plan=SavePlan.Prepare(docs,SaveMode.Copy,scope,output,docs);
   Check(plan.Items.Length==(scope==SaveScope.Metadata?2:3),"M9-freeze-targets-ignore-selection-filter-"+scope);
   Check(plan.Items.All(i=>i.Fields.Keys.All(t=>scope==SaveScope.All||i.Document.IsMapDraft(t)==(scope==SaveScope.Map))),"M9-frozen-fields-exact-page-scope-"+scope);
   var proof=await VerifiedMetadataDates.CreateAsync(plan.Items.SelectMany(i=>i.Fields),CancellationToken.None);
   foreach(var item in plan.Items){SavePlan.Require(item);await MetadataCopy.SaveValidatedAsync(tool,item.Document,output,item.Fields,proof);var next=await PhotoDocument.LoadAsync(tool,item.Target,inspect:true);foreach(var field in item.Fields)Check(MetadataFields.Matches(field.Key,next.Value(field.Key),field.Value),"M9-independent-product-readback-scoped-field-"+scope);}
   Check(docs.Select((d,i)=>d.Draft.Count==snapshots[i].Count&&d.Draft.All(p=>snapshots[i].TryGetValue(p.Key,out var value)&&value==p.Value)).All(x=>x),"M9-copy-save-retains-both-page-session-drafts-"+scope);
  }
  var failureOut=Path.Combine(folder,"failed-scope");Directory.CreateDirectory(failureOut);var failingItem=SavePlan.Prepare([docs[0]],SaveMode.Copy,SaveScope.All,failureOut,docs).Items.Single();var proofFail=await VerifiedMetadataDates.CreateAsync(failingItem.Fields);using(var cancel=new CancellationTokenSource()){cancel.Cancel();bool canceled=false;try{await MetadataCopy.SaveValidatedAsync(tool,docs[0],failureOut,failingItem.Fields,proofFail,cancel.Token);}catch(OperationCanceledException){canceled=true;}Check(canceled&&!Directory.EnumerateFileSystemEntries(failureOut).Any()&&docs[0].Draft.Count==snapshots[0].Count,"M9-cancelled-copy-has-no-output-and-keeps-draft");}
  File.Copy(docs[0].FilePath,failingItem.Target);var blockedHash=await PhotoDocument.HashAsync(failingItem.Target);bool existingRefused=false;try{await MetadataCopy.SaveValidatedAsync(tool,docs[0],failureOut,failingItem.Fields,proofFail);}catch(IOException){existingRefused=true;}Check(existingRefused&&await PhotoDocument.HashAsync(failingItem.Target)==blockedHash&&docs[0].Draft.Count==snapshots[0].Count,"M9-failed-existing-target-keeps-output-and-draft");
  var duplicate=false;try{SavePlan.Prepare([docs[0],docs[0]],SaveMode.Copy,SaveScope.All,Path.Combine(folder,"scoped-All"),docs);}catch(IOException){duplicate=true;}Check(duplicate,"M9-same-physical-target-duplicate-refused");
  var all=SavePlan.Prepare(docs,SaveMode.Copy,SaveScope.All,folder,docs);var map=SavePlan.Prepare(docs,SaveMode.Copy,SaveScope.Map,folder,docs);Check(all.Items.Count(i=>ReferenceEquals(i.Document,docs[0]))==1&&map.Items.Single(i=>ReferenceEquals(i.Document,docs[0])).Fields.Keys.All(docs[0].IsMapDraft),"M9-two-page-fields-one-physical-target-single-merged-item");
  Control<TextBox>("PhotoSearch").Text="";photos.SelectedItem=photos.Items[0];docs[0].ClearDraft();M3Call("RefreshPhotoRows");await Responsive();var baselinePosition=docs[0].Position();var baselineTime=docs[0].Value(docs[0].MainDateTag);var before=new[]{new Dictionary<string,string>(docs[0].Draft)};var clear=docs[0].BatchSnapshot();clear.StageLocationClear();
  var selected=typeof(MainWindow).GetProperty("Selected",BindingFlags.NonPublic|BindingFlags.Instance)!.GetValue(window)!;M3Call("CommitBatchDrafts",selected,before,new[]{new Dictionary<string,string>(clear.Draft)},new[]{0},new[]{clear});
  Check(docs[0].ClearLocationRequested&&docs[0].Position()is null&&PhotoGpxPlan.Point(docs[0],out var gpsReason)is null&&gpsReason=="缺GPS","M9-explicit-clear-suppresses-embedded-fallback-marker-and-GPX");
  Action("UndoLastApply");await Responsive();Check(!docs[0].ClearLocationRequested&&docs[0].Position()==baselinePosition&&docs[0].Value(docs[0].MainDateTag)==baselineTime,"M9-one-undo-restores-location-context-and-time");
  clear=docs[0].BatchSnapshot();clear.StageLocationClear();M3Call("CommitBatchDrafts",selected,before,new[]{new Dictionary<string,string>(clear.Draft)},new[]{0},new[]{clear});
  var clearOutput=Path.Combine(folder,"cleared-copy");Directory.CreateDirectory(clearOutput);var clearPlan=SavePlan.Prepare([docs[0]],SaveMode.Copy,SaveScope.Map,clearOutput,docs);var clearItem=clearPlan.Items.Single();await MetadataCopy.SaveValidatedAsync(tool,docs[0],clearOutput,clearItem.Fields,await VerifiedMetadataDates.CreateAsync(clearItem.Fields,CancellationToken.None));var cleared=await PhotoDocument.LoadAsync(tool,clearItem.Target,inspect:true);
  Check(cleared.Position()is null&&!cleared.Embedded.TryGetProperty("GPS:GPSLatitude",out _)&&!cleared.Embedded.TryGetProperty("GPS:GPSLongitude",out _),"M9-clear-copy-reopen-has-no-EXIF-or-XMP-coordinate-fallback");Check(cleared.Value(cleared.MainDateTag)==baselineTime&&PhotoDocument.LocationRegionTags.All(t=>cleared.Value(t).Length==0),"M9-clear-copy-keeps-capture-time-and-clears-associated-regions");
  Check((await PhotoGpxPlan.CreateAsync([cleared])).Count==0,"M9-reopened-clear-copy-not-GPX-eligible");Action("UndoLastApply");await Responsive();Check(File.Exists(clearItem.Target)&&docs[0].Position()==baselinePosition,"M9-undo-does-not-remove-already-saved-clear-copy");
  var pairedRoot=Path.Combine(folder,"paired-clear-input");Directory.CreateDirectory(pairedRoot);var pairedPath=Path.Combine(pairedRoot,"Paired.jpg");File.Copy(docs[0].FilePath,pairedPath);File.WriteAllText(Path.ChangeExtension(pairedPath,".xmp"),"<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description rdf:about=\"\" xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\" xmlns:exif=\"http://ns.adobe.com/exif/1.0/\" xmlns:photoshop=\"http://ns.adobe.com/photoshop/1.0/\" xmp:CreateDate=\"2024-01-02T01:02:03.123456+08:00\" exif:GPSLatitude=\"50,0.06N\" exif:GPSLongitude=\"10,0.06E\" photoshop:City=\"Synthetic Sidecar City\"/></rdf:RDF></x:xmpmeta>");
  var pairedDoc=await PhotoDocument.LoadAsync(tool,pairedPath,inspect:true);var pairedHash=pairedDoc.SourceHash;var sidecarHash=pairedDoc.SidecarHash;var pairedTime=pairedDoc.Value(pairedDoc.MainDateTag);pairedDoc.StageLocationClear();var pairedOut=Path.Combine(folder,"paired-clear-copy");Directory.CreateDirectory(pairedOut);var pairedPlan=SavePlan.Prepare([pairedDoc],SaveMode.Copy,SaveScope.Map,pairedOut,[pairedDoc]);var pairedItem=pairedPlan.Items.Single();await MetadataCopy.SaveValidatedAsync(tool,pairedDoc,pairedOut,pairedItem.Fields,await VerifiedMetadataDates.CreateAsync(pairedItem.Fields));var pairedReload=await PhotoDocument.LoadAsync(tool,pairedItem.Target,inspect:true);
  Check(pairedReload.Position()is null&&!pairedReload.Embedded.TryGetProperty("GPS:GPSLatitude",out _)&&pairedReload.Sidecar is {} sidecar&&!sidecar.TryGetProperty("XMP-exif:GPSLatitude",out _),"M9-qualified-JPEG-and-XMP-copy-both-clear-coordinate-fallback");Check(pairedReload.Value(pairedReload.MainDateTag)==pairedTime&&pairedReload.Value("IPTC:City").Length==0&&PhotoDocument.LocationRegionTags.All(t=>pairedReload.Value(t).Length==0),"M9-paired-clear-keeps-sidecar-time-and-clears-image-IPTC-plus-sidecar-region");Check(await PhotoDocument.HashAsync(pairedPath)==pairedHash&&await PhotoDocument.HashAsync(pairedDoc.SidecarPath!)==sidecarHash,"M9-paired-clear-preserves-both-original-source-SHA");
  var regionRoot=Path.Combine(folder,"paired-region-only");Directory.CreateDirectory(regionRoot);var regionPath=Path.Combine(regionRoot,"RegionOnly.jpg");File.Copy(docs[2].FilePath,regionPath);await tool.RunAsync(["-overwrite_original","-charset","IPTC=UTF8","-IPTC:City=Synthetic paired region only","--",regionPath],rejectWarnings:true);File.WriteAllText(Path.ChangeExtension(regionPath,".xmp"),"<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description rdf:about=\"\"/></rdf:RDF></x:xmpmeta>");var regionOnly=await PhotoDocument.LoadAsync(tool,regionPath,inspect:true);Check(regionOnly.Position()is null,"M9-region-only-pair-starts-without-coordinates");regionOnly.StageLocationClear();Check(regionOnly.ClearLocationRequested&&regionOnly.Draft.TryGetValue("XMP-exif:GPSLatitude",out var clearLat)&&clearLat.Length==0&&regionOnly.Draft.TryGetValue("XMP-exif:GPSLongitude",out var clearLon)&&clearLon.Length==0,"M9-explicit-clear-intent-survives-empty-coordinate-pruning");var regionOutput=Path.Combine(folder,"region-only-copy");Directory.CreateDirectory(regionOutput);var regionItem=SavePlan.Prepare([regionOnly],SaveMode.Copy,SaveScope.Map,regionOutput,[regionOnly]).Items.Single();await MetadataCopy.SaveValidatedAsync(tool,regionOnly,regionOutput,regionItem.Fields,await VerifiedMetadataDates.CreateAsync(regionItem.Fields));var regionReload=await PhotoDocument.LoadAsync(tool,regionItem.Target,inspect:true);Check(regionReload.Position()is null&&regionReload.Value("IPTC:City").Length==0,"M9-paired-image-region-clears-even-without-any-GPS");
  var noLocation=await PhotoDocument.LoadAsync(tool,docs[2].FilePath,inspect:true);noLocation.StageLocationClear();Check(!noLocation.ClearLocationRequested&&noLocation.Draft.Count==0,"M9-no-location-no-region-clear-is-no-net-change");
  bool Point(string? kind,int revision=3,int epoch=4)=>MapMessage.TryEdit(MapMessage.Page,JsonSerializer.Serialize(new{type="point",longitude=10,latitude=50,editKind=kind,revision,epoch}),3,4,true,true);
  Check(!Point(null)&&Point("double-click")&&Point("drag")&&!Point("drag",2)&&!Point("drag",3,5),"M9-map-single-click-preview-only-explicit-gesture-revision-epoch-required");Check(!MapMessage.TryEdit(MapMessage.Page,"{\"type\":\"point\",\"longitude\":10,\"latitude\":50,\"editKind\":\"drag\",\"revision\":3,\"epoch\":4}",3,4,true,false)&&!MapMessage.TryEdit(MapMessage.GooglePage,"{}",3,4,true,true),"M9-disabled-gesture-and-unlicensed-provider-never-stage");
  M3Call("M1OpenSettings",window,new RoutedEventArgs());await Responsive();var settings=(Window)Field("settingsWindow")!;Control<TabControl>("SettingsPages").SelectedIndex=0;var picker=M2Children(settings).OfType<ComboBox>().First();picker.Focus();picker.IsDropDownOpen=true;await Responsive();settings.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,PresentationSource.FromVisual(settings),0,Key.Escape){RoutedEvent=Keyboard.PreviewKeyDownEvent});await Responsive();Check(settings.IsVisible&&!picker.IsDropDownOpen,"M9-Escape-closes-expanded-picker-without-closing-settings");settings.Close();await Responsive();
  Control<DockPanel>("M1PhotoSidebar").Visibility=Visibility.Visible;Control<RadioButton>("M2NarrowPhotos").IsChecked=true;await Responsive();var button=M2Children(Control<StackPanel>("M1PhotoActions")).OfType<Button>().Single(b=>AutomationProperties.GetName(b)==(string)window.FindResource("M1.GpsCopy"));var label=(TextBlock)button.Content;
  foreach(var size in new[]{(1193d,736d,13d),(720d,480d,13d),(720d,480d,15.667d)}){window.Width=size.Item1;window.Height=size.Item2;window.FontSize=size.Item3;await Responsive();label.BringIntoView();await Responsive();var formatted=new FormattedText(label.Text,CultureInfo.CurrentUICulture,label.FlowDirection,new Typeface(label.FontFamily,label.FontStyle,label.FontWeight,label.FontStretch),label.FontSize,Brushes.Black,VisualTreeHelper.GetDpi(label).PixelsPerDip){MaxTextWidth=label.ActualWidth};Check(label.ActualWidth>50&&label.ActualHeight+.75>=formatted.Height,$"M9-M7-review-sidebar-entire-long-label-real-layout-{size} ({label.ActualWidth:F2} × {label.ActualHeight:F2}, needs {formatted.Height:F2})");}
  window.Width=1193;window.Height=736;window.FontSize=13;Control<DockPanel>("M1PhotoSidebar").Visibility=Visibility.Collapsed;
  foreach(var pair in hashes)Check(await PhotoDocument.HashAsync(pair.Key)==pair.Value,"M9-all-original-synthetic-source-SHA-unchanged");
  foreach(var doc in docs)doc.ClearDraft();M3Call("SaveUi",ui);M3Call("RefreshPhotoRows");M3Set("renameSchemeBaseline",M3Call("EditedScheme",Guid.NewGuid(),null));
  File.WriteAllText(Path.Combine(folder,"m9-results.json"),JsonSerializer.Serialize(new{buildSha=Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(typeof(MainWindow).Assembly.Location))),passed=evidence.Count,evidence,scope="WPF controls, scoped copies, actual ExifTool reread and fixed-host date projections; native steps recorded separately"},new JsonSerializerOptions{WriteIndented=true}));
 }
 static async Task M9LanguageChecks(){
  await ImportDone();var photos=Control<ListBox>("Photos");var docs=photos.Items.Cast<object>().Select(Doc).ToArray();docs[0].SetDraft(new Dictionary<string,string>{{"XMP-dc:Title","Synthetic 原文 unchanged"}});M3Call("M9RefreshSave");
  Check(Control<Button>("SaveButton").Content.ToString()==L10n.Text("保存全部副本")&&(L10n.Language=="zh-Hans"||Control<Button>("SaveButton").Content.ToString()!="保存全部副本"),"M9-real-common-save-button-seven-language-"+L10n.Language);
  Action("M1OpenSettings");await Responsive();var settings=(Window)Field("settingsWindow")!;Control<TabControl>("SettingsPages").SelectedIndex=1;await Responsive();var boxes=M2Children(settings).OfType<CheckBox>().Select(b=>b.Content?.ToString()).ToArray();
  Check(boxes.Contains(L10n.Text("允许双击编辑定位"))&&boxes.Contains(L10n.Text("允许拖动定位标记"))&&boxes.Contains(L10n.Text("位置显示查询"))&&boxes.Contains(L10n.Text("保存定位时自动补地区")),"M9-real-settings-independent-preferences-seven-language-"+L10n.Language);settings.Close();
  Exception? helpError=null;var visit=window.Dispatcher.BeginInvoke(async()=>{Window? dialog=null;try{dialog=Application.Current.Windows.Cast<Window>().Single(w=>w!=window&&M2Children(w).Contains(Control<Expander>("PhotoGpxPanel")));await Responsive();var key="冻结当前有效GPS与主时间（含已确认草稿）；显式偏移优先，无偏移按当前批次相机时区解释。缺少WGS84、歧义或无法无损适配时跳过，不回退旧时间，不删重复点。";var help=M2Children(dialog).OfType<TextBlock>().Single(t=>t.Text==L10n.Text(key));Check(help.IsVisible&&help.ActualHeight>0&&(L10n.Language=="zh-Hans"||help.Text!=key),"M9-real-GPX-help-explains-offset-free-session-zone-"+L10n.Language);dialog.Close();}catch(Exception error){helpError=error;dialog?.Close();}});M3Call("M4OpenPhotoGpx",window,new RoutedEventArgs());await visit;if(helpError is not null)throw helpError;Control<TabControl>("WorkspaceTabs").SelectedIndex=0;
  Control<DockPanel>("M1PhotoSidebar").Visibility=Visibility.Visible;Control<RadioButton>("M2NarrowPhotos").IsChecked=true;await Responsive();var button=M2Children(Control<StackPanel>("M1PhotoActions")).OfType<Button>().Single(b=>AutomationProperties.GetName(b)==(string)window.FindResource("M1.GpsCopy"));var label=(TextBlock)button.Content;
  foreach(var size in new[]{(1193d,736d,13d),(720d,480d,13d),(720d,480d,15.667d)}){window.Width=size.Item1;window.Height=size.Item2;window.FontSize=size.Item3;await Responsive();label.BringIntoView();await Responsive();var formatted=new FormattedText(label.Text,CultureInfo.CurrentUICulture,label.FlowDirection,new Typeface(label.FontFamily,label.FontStyle,label.FontWeight,label.FontStretch),label.FontSize,Brushes.Black,VisualTreeHelper.GetDpi(label).PixelsPerDip){MaxTextWidth=label.ActualWidth};Check(label.ActualWidth>50&&label.ActualHeight+.75>=formatted.Height,"M9-real-long-sidebar-label-"+L10n.Language+"-"+size);}
  Check(docs[0].Value("XMP-dc:Title")=="Synthetic 原文 unchanged","M9-UI-translation-does-not-translate-metadata");foreach(var doc in docs)doc.ClearDraft();
  File.WriteAllText(Path.Combine(folder,"m9-language-results.json"),JsonSerializer.Serialize(new{buildSha=Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(typeof(MainWindow).Assembly.Location))),language=L10n.Language,passed=evidence.Count,evidence},new JsonSerializerOptions{WriteIndented=true}));
 }

}
