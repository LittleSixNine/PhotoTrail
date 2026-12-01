using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

namespace PhotoTrail.Windows;

public partial class MainWindow
{
    // Preserve the old top-level track import of drop/CLI folders; photo recursion is independent.
    static Task<string[]> LegacyTrackInputsAsync(IEnumerable<string> paths)=>Task.Run(()=>paths.SelectMany(path=>Directory.Exists(path)&&(File.GetAttributes(path)&FileAttributes.ReparsePoint)==0?Directory.EnumerateFiles(path).Where(IsTrack):IsTrack(path)?new[]{path}:Array.Empty<string>()).Take(ImportQueue.MaximumFiles).Distinct(StringComparer.OrdinalIgnoreCase).ToArray());
    CancellationTokenSource? importCancellation;ImportQueue? importQueue;bool importPaused,importRunning;int importAccepted,importRead,importReading;bool importPairing;DispatcherTimer? importTimer;
    double importEnumerationMs,importMetadataMs,importAcceptanceMs,firstThumbnailMs=-1;long importStartTicks;
    internal record PhotoDisplayGroup(long Id,string Label);
    private async Task ImportAsync(IEnumerable<string> paths)
    {
        if(importRunning||busy){ImportProgress.Text=L10n.Text("已有任务运行；本次新导入未加入，请等待安全结束。");return;}var inputs=paths.Where(p=>!p.StartsWith("--",StringComparison.Ordinal)).ToArray();if(inputs.Length==0)return;
        var known=photos.Select(r=>r.Document.FilePath).ToArray();var remembered=photos.Where(r=>r.PhysicalIdentity is not null).ToDictionary(r=>r.Document.FilePath,r=>r.PhysicalIdentity!,StringComparer.OrdinalIgnoreCase);var recursive=settings.RecursiveImport;importPairing=settings.PairImport;importRunning=true;importPaused=false;importAccepted=importRead=importReading=0;
        LastImportDetails.IsExpanded=false;LastImportDetails.Visibility=Visibility.Collapsed;LastImportErrors.Text="";ImportProgress.ToolTip=null;
        importCancellation=new();var token=importCancellation.Token;using var queue=new ImportQueue();importQueue=queue;
        var clock=System.Diagnostics.Stopwatch.StartNew();importStartTicks=System.Diagnostics.Stopwatch.GetTimestamp();firstThumbnailMs=-1;importMetadataMs=importAcceptanceMs=0;var exif=Interlocked.Read(ref ExifToolClient.RequestCount);var dates=Interlocked.Read(ref DateAdapter.StartedProcesses);
        importTimer=new DispatcherTimer(TimeSpan.FromMilliseconds(100),DispatcherPriority.Background,(_,_)=>RefreshImportProgress(),Dispatcher);importTimer.Start();ReadButton.IsEnabled=FolderButton.IsEnabled=false;ImportPause.IsEnabled=true;
        var producer=Task.Run(async()=>{var enumeration=System.Diagnostics.Stopwatch.StartNew();try{await queue.EnumerateAsync(inputs,recursive,known,token,remembered);}finally{importEnumerationMs=enumeration.Elapsed.TotalMilliseconds;}});bool cancelled=false;
        try{
            var tool=Tool();
            while(true){queue.Paused=importPaused||busy;var batch=await queue.TakeAsync(token);if(batch.Length==0)break;
                // A started read completes; saving/application owns acceptance until its safe end.
                importReading=batch.Length;var readClock=System.Diagnostics.Stopwatch.StartNew();var readings=await PhotoDocument.LoadBatchAsync(tool,batch.Select(s=>s.Path).ToArray(),CancellationToken.None,inspect:true);importMetadataMs+=readClock.Elapsed.TotalMilliseconds;importReading=0;importRead+=readings.Count;
                while(importPaused||busy){queue.Paused=true;await Task.Delay(30,token);}token.ThrowIfCancellationRequested();
                var acceptClock=System.Diagnostics.Stopwatch.StartNew();for(int i=0;i<readings.Count;i++){
                    var reading=readings[i];if(reading.Document is not {} doc){queue.Error(Path.GetFileName(reading.FilePath)+"："+L10n.Message(reading.Error??""),false);continue;}
                    try{await Task.Run(()=>batch[i].RequireCurrent(),token);await doc.EnsureUnchangedAsync(token);if(doc.InspectionError.Length>0||doc.DateReadFailure.Length>0)throw new IOException(L10n.Text("完整来源／共享日期尚未准备成功，未接纳。"));
                        while(busy)await Task.Delay(30,token);token.ThrowIfCancellationRequested();batch[i].RequireCurrent();if(photos.Any(r=>r.Document.FilePath.Equals(doc.FilePath,StringComparison.OrdinalIgnoreCase))){queue.Skipped++;continue;}
                        var row=new PhotoRow(doc){PairEligible=importPairing,PhysicalIdentity=batch[i].Identity};photos.Add(row);importAccepted++;
                    }catch(OperationCanceledException){throw;}catch(Exception error)when(error is IOException or UnauthorizedAccessException or ArgumentException){queue.Error(Path.GetFileName(doc.FilePath)+"："+error.Message,false);}
                }
                RefreshPhotoCount();SyncPhotoStrip();importAcceptanceMs+=acceptClock.Elapsed.TotalMilliseconds;
            }
            await producer;
        }catch(OperationCanceledException){cancelled=true;}catch(Exception error){queue.Error(error.Message,false);}
        finally{
            importCancellation.Cancel();try{await producer;}catch(OperationCanceledException){}catch(Exception error){queue.Error(error.Message,true);}
            importTimer.Stop();importTimer=null;importRunning=false;importQueue=null;ImportPause.IsEnabled=false;ImportPause.Content=L10n.Text("暂停准备");ImportPending.ItemsSource=null;ReadButton.IsEnabled=FolderButton.IsEnabled=!busy;
            importMilliseconds=clock.Elapsed.TotalMilliseconds;importExifToolRequests=Interlocked.Read(ref ExifToolClient.RequestCount)-exif;importDateHostRequests=Interlocked.Read(ref DateAdapter.StartedProcesses)-dates;
        }
        if(!busy&&!InspectorHasInput()&&Photos.SelectedIndex<0&&photos.Count>0)Photos.SelectedIndex=0;
        foreach(var row in photos)if(queue.KnownFailures.TryGetValue(row.Document.FilePath,out var error))row.Document.InspectionError="来源重新核对失败，旧快照保留："+error;
        if(!busy&&!InspectorHasInput())RefreshSelection();else RefreshPhotoCount();_ = PostPhotosAsync();
        ImportProgress.Text=L10n.Format("{0}：发现{1}，已读{2}，接纳{3}，跳过{4}，目录失败{5}，文件失败{6}；未接纳{7}。已接纳与原草稿保留。",(cancelled?L10n.Text("已取消"):L10n.Text("准备结束")),queue.Discovered,importRead,importAccepted,queue.Skipped,queue.DirectoryFailures,queue.FileFailures,Math.Max(0,queue.Discovered-importAccepted));
        var errors=string.Join("\n",queue.Errors);
        ImportProgress.ToolTip=errors;
        if(!busy)Status.Text=ImportProgress.Text+(queue.Errors.Count>0?"\n"+queue.Errors[0]:"");
        if(queue.Errors.Count>0 || (busy&&cancelled))
        {
            LastImportDetails.Header=L10n.Text("导入详情");
            LastImportErrors.Text=ImportProgress.Text+(errors.Length>0?"\n"+errors:"");
            LastImportDetails.Visibility=Visibility.Visible;
        }
    }
    void RefreshImportProgress()
    {
        RefreshM1Shell();
        if(importQueue is not {} queue)return;queue.Paused=importPaused||busy;
        ImportProgress.Text=L10n.Format("{0}：已发现{1}，当前读取{2}，已读{3}，已接纳{4}，等待{5}，跳过{6}，目录失败{7}，文件失败{8}。",(busy?L10n.Text("等待保存／应用安全节点"):importPaused?L10n.Text("暂停等待项"):queue.EnumerationComplete?L10n.Text("读取／接纳"):L10n.Text("枚举中，总数未知")),queue.Discovered,importReading,importRead,importAccepted,queue.Waiting.Length,queue.Skipped,queue.DirectoryFailures,queue.FileFailures);
        var chosen=(ImportPending.SelectedItem as ImportSource)?.Path;ImportPending.ItemsSource=queue.Waiting;if(chosen is not null)ImportPending.SelectedItem=queue.Waiting.FirstOrDefault(s=>s.Path==chosen);
    }
    void PauseImport(object sender,RoutedEventArgs e){if(!importRunning)return;importPaused=!importPaused;importQueue!.Paused=importPaused||busy;ImportPause.Content=importPaused?L10n.Text("继续准备"):L10n.Text("暂停准备");RefreshImportProgress();}
    void PrioritizeImport(object sender,SelectionChangedEventArgs e){if(ImportPending.SelectedItem is ImportSource source)importQueue?.Prioritize(source.Path);}
    void ImportOptionsChanged(object sender,RoutedEventArgs e){if(!IsLoaded||restoringSettings)return;settings=settings with{RecursiveImport=ImportRecursive.IsChecked==true,PairImport=ImportPair.IsChecked==true};SaveSettings();ImportProgress.Text=L10n.Text("导入选项已保存，仅作用下一次导入；当前队列和既有成员不重组。");}
    readonly Dictionary<string,HashSet<PhotoRow>> pairMembers=new(StringComparer.OrdinalIgnoreCase);
    readonly Dictionary<string,PhotoDocument> sessionDocuments=new(StringComparer.OrdinalIgnoreCase);
    internal PhotoDocument? RenameThumbnailDocument(object? row)
    {
        var path=row switch{RenameFile file=>file.Source,RenameOutcome outcome=>outcome.Current,_=>null};
        return path is null?null:sessionDocuments.GetValueOrDefault(path);
    }
    void PhotoPairsChanged(object? sender,System.Collections.Specialized.NotifyCollectionChangedEventArgs change)
    {
        if(change.Action==System.Collections.Specialized.NotifyCollectionChangedAction.Move)return;
        if(change.Action==System.Collections.Specialized.NotifyCollectionChangedAction.Reset){pairMembers.Clear();sessionDocuments.Clear();return;}
        var affected=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        void UpdateMembers(System.Collections.IList? items,bool adding)
        {
            if(items is null)return;
            foreach(PhotoRow row in items)
            {
                if(adding)sessionDocuments[row.Document.FilePath]=row.Document;
                else sessionDocuments.Remove(row.Document.FilePath);
                if(!row.PairEligible || (row.Document.FileType!="JPEG" && !ImportSource.Raw(row.Document.FileType)))continue;
                var stem=ImportSource.Stem(row.Document.FilePath);
                if(!pairMembers.TryGetValue(stem,out var members))
                {
                    if(!adding)continue;
                    pairMembers[stem]=members=[];
                }
                if(adding)members.Add(row);else members.Remove(row);
                if(members.Count==0)pairMembers.Remove(stem);
                affected.Add(stem);
            }
        }
        UpdateMembers(change.OldItems,false);
        UpdateMembers(change.NewItems,true);
        foreach(var stem in affected)
        {
            if(!pairMembers.TryGetValue(stem,out var members))continue;
            var jpeg=members.FirstOrDefault(row=>row.Document.FileType=="JPEG");
            bool paired=members.Count==2 && jpeg is not null && members.Any(row=>ImportSource.Raw(row.Document.FileType));
            var pair=paired?new PhotoDisplayGroup(members.Min(row=>row.Imported),Path.GetFileNameWithoutExtension(jpeg!.Document.FilePath)+" · JPG／RAW配对"):null;
            foreach(var row in members)
            {
                row.DisplayGroup=pair??new(row.Imported,"");
                row.PairStatus=paired?(ReferenceEquals(row,jpeg)?"JPEG主视图；RAW成员独立来源":"RAW成员；元数据与旁车独立，写入资格不扩展")
                    :members.Count>1?"同主体配对歧义；成员独立保留，不自动传播修改":"独立来源";
                row.NotifyChanged();
            }
        }
    }
}
