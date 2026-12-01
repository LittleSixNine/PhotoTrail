using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using PhotoTrail.Windows;

static partial class Program
{
    static async Task WindowsPhotoChecks()
    {
        await ImportDone();
        var photos=Control<ListBox>("Photos");
        var jpeg=R06Rows().Single(row=>Path.GetFileName(Doc(row).FilePath)=="01-Synthetic.jpg");
        var doc=Doc(jpeg);
        var original=await PhotoDocument.HashAsync(doc.FilePath);
        var inputs=Path.Combine(folder,"inputs");
        var illustrations=R06Rows().Where(row=>new[]{"GIF","BMP","WEBP","AVIF","JP2"}.Contains(Doc(row).FileType)).ToArray();
        Check(illustrations.Select(row=>Doc(row).FileType).Distinct().Count()==5 && illustrations.All(row=>!Doc(row).CanStage),"five-static-formats-imported-with-readonly-metadata");

        foreach(var row in illustrations.Where(r=>Doc(r).FileType is "GIF" or "BMP"))
        {
            var bitmap=await window.LoadThumbnailAsync(Doc(row),160,1,true,default);
            Check(bitmap.PixelWidth>0 && bitmap.PixelHeight>0,"production-thumbnail-"+Doc(row).FileType);
        }

        var previewResults=new Dictionary<string,string>();
        foreach(var row in R06Rows().Where(r=>Doc(r).FileType is "HEIC" or "RAF" or "WEBP" or "JP2" or "AVIF"))
        {
            var d=Doc(row);
            try
            {
                var bitmap=await window.LoadThumbnailAsync(d,160,1,true,default);
                if(Path.GetFileName(d.FilePath).Equals("IMG_5654.HEIC",StringComparison.OrdinalIgnoreCase))
                    Check(Math.Max(bitmap.PixelWidth,bitmap.PixelHeight)>1,"camera-HEIC-never-reports-1px-placeholder-as-a-preview");
                previewResults[d.FileType]=$"{bitmap.PixelWidth}x{bitmap.PixelHeight}";
            }
            catch(Exception error) when(error is NotSupportedException or FileFormatException)
            {
                previewResults[d.FileType]=error.GetType().Name;
            }
            Check(d.InspectionError.Length==0 && d.SourceHash==await PhotoDocument.HashAsync(d.FilePath),"preview-leaves-metadata-and-source-available-"+d.FileType);
        }

        Control<CheckBox>("ImportPair").IsChecked=true;
        var pair=Path.Combine(folder,"pair");Directory.CreateDirectory(pair);
        string Copy(string source,string name){var dest=Path.Combine(pair,name);File.Copy(source,dest);return dest;}
        await ImportMore(Copy(doc.FilePath,"group.jpg"),Copy(Path.Combine(inputs,"paired.dng"),"group.dng"));
        object[] Group()=>R06Rows().Where(r=>Path.GetDirectoryName(Doc(r).FilePath)==pair).ToArray();
        int GroupCount()=>Group().Select(r=>r.GetType().GetProperty("DisplayGroup")!.GetValue(r)).Distinct().Count();
        Check(Group().Length==2 && GroupCount()==1,"one-jpeg-and-one-raw-form-a-group");
        await ImportMore(Copy(doc.FilePath,"group.jpeg"));
        Check(Group().Length==3 && GroupCount()==3,"late-second-jpeg-splits-ambiguous-pair");
        photos.SelectedItems.Clear();photos.SelectedItem=Group().Single(r=>Path.GetExtension(Doc(r).FilePath)==".jpeg");
        Action("RemovePhotos");Check(Group().Length==2 && GroupCount()==1,"removing-ambiguity-regroups-surviving-pair");
        Action("UndoRemovePhotos");await RemoveSettled();
        Check(Group().Length==3 && GroupCount()==3,"undo-restores-independent-ambiguous-members");

        photos.SelectedItems.Clear();photos.SelectedItem=jpeg;
        Control<ComboBox>("InspectorView").SelectedIndex=1;Input("MetadataSearch","");await Responsive();
        var iso=InspectorRows().First(r=>r.EditTag=="ExifIFD:ISO" && r.CanEdit);
        M2Invoke("OpenWorkflowFields",(object)new[]{iso});await Responsive();
        var cards=(StackPanel)Field("workflowCards")!;
        var value=M2Children(cards).OfType<TextBox>().Single(t=>AutomationProperties.GetName(t)=="参数（列表每行一项）");
        value.Text="200.5";M2Invoke("ApplyWorkflow");await BatchWait();
        Check(doc.Draft.Count==0 && value.Text=="200.5","fractional-ISO-refused-input-retained");
        value.Text="400";M2Invoke("ApplyWorkflow");await BatchWait();
        Check(doc.Draft.Count==1 && doc.Value("ExifIFD:ISO")=="400","exact-ISO-applied-alone");
        M2Invoke("SetPresetChain",new MetadataPreset("新预设",Array.Empty<MetadataOperation>()));
        ((Window)Field("metadataWindow")!).Close();await Responsive();
        var output=Path.Combine(folder,"iso-copy");Directory.CreateDirectory(output);
        Input("OutputFolder",output);Action("PrepareSaveAll");await BatchWait();
        Check(Control<Button>("ExecuteSaveButton").IsEnabled,"iso-copy-plan-frozen");
        Action("ExecuteSavePlan");await BatchWait();
        var copy=Directory.GetFiles(output).Single();
        var tool=new ExifToolClient(Environment.GetEnvironmentVariable("PHOTOTRAIL_EXIFTOOL")!);
        var read=await PhotoDocument.LoadAsync(tool,copy,inspect:true);
        Check(read.Value("ExifIFD:ISO")=="400" && read.Draft.Count==0 && doc.Draft.Count==1,"independent-ISO-400-reread");
        Check(await PhotoDocument.HashAsync(doc.FilePath)==original && PixelHash(doc.FilePath)==PixelHash(copy),"ISO-save-preserves-original-SHA-and-decoded-pixels");

        var failedDir=Path.Combine(folder,"no-tool");Directory.CreateDirectory(failedDir);
        Input("OutputFolder",failedDir);Action("PrepareSaveAll");await BatchWait();
        var prior=Environment.GetEnvironmentVariable("PHOTOTRAIL_EXIFTOOL");
        try
        {
            Environment.SetEnvironmentVariable("PHOTOTRAIL_EXIFTOOL",null);
            Action("ExecuteSavePlan");await BatchWait();
            Check(Status.Contains("失败 1") && Control<TextBox>("SaveSummary").Text.Contains("未执行；草稿保留。") && !Directory.EnumerateFiles(failedDir).Any() && doc.Draft.Count==1,"failed-copy-counted-and-draft-retained");
        }
        finally{Environment.SetEnvironmentVariable("PHOTOTRAIL_EXIFTOOL",prior);}
        doc.ClearDraft();
        File.WriteAllText(Path.Combine(folder,"windows-photo-checks.json"),JsonSerializer.Serialize(new{buildSha=Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(typeof(MainWindow).Assembly.Location))),evidence,previewResults}));
    }

    static string PixelHash(string path)
    {
        using var file=File.OpenRead(path);
        var frame=BitmapDecoder.Create(file,BitmapCreateOptions.IgnoreColorProfile,BitmapCacheOption.OnLoad).Frames[0];
        var bitmap=new FormatConvertedBitmap(frame,PixelFormats.Bgra32,null,0);
        int stride=checked(bitmap.PixelWidth*4);
        var pixels=new byte[checked(stride*bitmap.PixelHeight)];
        bitmap.CopyPixels(pixels,stride,0);
        return Convert.ToHexString(SHA256.HashData(pixels));
    }
}
