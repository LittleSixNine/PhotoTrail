using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

static partial class Program
{
    static async Task WorkspaceDesignChecks()
    {
        await ImportDone();
        var photos = Control<ListView>("Photos");
        Check(photos.Items.Count >= 3, "display fixtures imported");
        var sample = Doc(photos.Items[1]);
        sample.SetDraft(new Dictionary<string,string> { ["XMP-dc:Title"]="PhotoTrail" });
        M3Call("RefreshPhotoRows");
        photos.SelectedIndex = 0;
        window.Width = 1280;
        window.Height = 800;
        var root = (FrameworkElement)window.Content;
        var theme = Control<ComboBox>("ThemeChoice");
        theme.SelectedIndex = 1;
        async Task Capture(string name, bool dark = false)
        {
            await Responsive();
            await Task.Delay(350);
            root.UpdateLayout();
            var bitmap = new RenderTargetBitmap((int)Math.Ceiling(root.ActualWidth),
                (int)Math.Ceiling(root.ActualHeight), 96, 96, PixelFormats.Pbgra32);
            var backdrop = new DrawingVisual();
            using (var draw = backdrop.RenderOpen())
                draw.DrawRectangle(dark ? Brushes.Black : Brushes.White, null, new Rect(root.RenderSize));
            bitmap.Render(backdrop);
            bitmap.Render(root);
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(bitmap));
            using var stream = File.Create(Path.Combine(folder, name + ".png"));
            encoder.Save(stream);
        }
        var fields = Control<DataGrid>("MetadataGrid");
        await Responsive();
        Check(fields.IsVisible && fields.Items.Count > 0, "selected photo displays metadata");
        var progress = Control<ProgressBar>("ReadProgress");
        Check(progress.IsVisible && progress.Maximum == photos.Items.Count && progress.Value == photos.Items.Count, "read progress matches imported photos");
        Check(Control<Button>("WorkspaceComposeButton").IsVisible && Control<Button>("WorkspacePresetButton").IsVisible, "batch rules and saved presets reachable from inspector");
        var navigation = Control<RadioButton>("MetadataNavigation");
        var actions = Control<WrapPanel>("M1TopActions");
        var lastTab = Control<RadioButton>("RenameNavigation");
        Rect Bounds(FrameworkElement item) => item.TransformToAncestor(root).TransformBounds(new Rect(item.RenderSize));
        var actionBounds = Bounds(actions);
        Check(Bounds(navigation).Width > 0 && !Bounds(lastTab).IntersectsWith(actionBounds),
            "navigation and file actions do not overlap");
        await Capture("metadata");
        var rows = Visuals(photos).OfType<ListViewItem>().Where(row => !row.IsSelected).Take(2).ToArray();
        var fills = rows.Select(row => ((Border)row.Template.FindName("Row", row)).Background?.ToString()).ToArray();
        Check(fills.Length == 2 && fills[0] != fills[1], "consecutive unselected photos have alternating backgrounds");
        Control<RadioButton>("RenameNavigation").IsChecked = true;
        photos.SelectAll();
        Action("RefreshRenameOrder");
        await RenameWait();
        Check(Control<DataGrid>("RenamePreview").Items.Count >= 3,"rename shows selected photo names");
        await Capture("rename");
        var renameTable = Control<DataGrid>("RenamePreview");
        var thumbnailCell = (ContentPresenter)renameTable.Columns.OfType<DataGridTemplateColumn>().First().GetCellContent(renameTable.Items[0]);
        var thumbnail = (PhotoTrail.Windows.PhotoThumbnail)VisualTreeHelper.GetChild(thumbnailCell, 0);
        var sourcePath = renameTable.Items[0].GetType().GetProperty("Source")?.GetValue(renameTable.Items[0]) as string;
        Check(sourcePath is not null && thumbnail.Document?.FilePath == sourcePath, "rename preview thumbnail resolves the row source");
        Check(((Image)thumbnail.Children[0]).Source is not null, "rename thumbnail rendered");
        photos.SelectedIndex = -1;
        photos.SelectedIndex = 0;
        Check(Control<DataGrid>("RenamePreview").IsVisible, "rename preview visible");
        Control<RadioButton>("MapNavigation").IsChecked = true;
        var browser = Control<Microsoft.Web.WebView2.Wpf.WebView2>("MapView");
        bool liveMap = Environment.GetEnvironmentVariable("PHOTOTRAIL_CHECK_OPEN_MAP") == "1";
        for (int i = 0; i < (liveMap ? 350 : 60); i++)
        {
            if (browser.CoreWebView2 is { } view && view.Source.StartsWith("https://phototrail.local/", StringComparison.Ordinal))
            {
                if (await view.ExecuteScriptAsync("document.readyState") == "\"complete\"" &&
                    (!liveMap || (bool)Field("mapReady")!)) break;
            }
            await Task.Delay(200);
        }
        if (liveMap) Check((bool)Field("mapReady")!, "public basemap reports ready");
        await Capture("map");
        if (browser.CoreWebView2 is { } webView && webView.Source.StartsWith("https://phototrail.local/", StringComparison.Ordinal))
        {
            using var preview = File.Create(Path.Combine(folder, "map-webview.png"));
            await webView.CapturePreviewAsync(Microsoft.Web.WebView2.Core.CoreWebView2CapturePreviewImageFormat.Png,preview);
            var mapBounds = Bounds(browser);
            File.WriteAllText(Path.Combine(folder,"map-bounds.json"), System.Text.Json.JsonSerializer.Serialize(
                new { mapBounds.X, mapBounds.Y, mapBounds.Width, mapBounds.Height }));
        }
        Check(Control<Grid>("M4MapWorkspace").IsVisible, "map workspace visible");
        Control<RadioButton>("MetadataNavigation").IsChecked = true;
        theme.SelectedIndex = 2;
        await Capture("metadata-dark", true);
        window.Width = 780;
        window.Height = 620;
        await Responsive();
        Control<RadioButton>("M2NarrowFields").IsChecked = true;
        await Capture("narrow", true);
        Check(fields.IsVisible && !photos.IsVisible && photos.SelectedItems.Count == 1,
            "narrow inspector retains photo selection");
        window.Width = 720;
        window.Height = 480;
        await Responsive();
        await Capture("minimum", true);
        Check(fields.ActualHeight > 90 && fields.ActualWidth > 600,
            $"minimum inspector usable ({fields.ActualWidth:F0} × {fields.ActualHeight:F0})");
        sample.ClearDraft();
        M3Call("RefreshPhotoRows");
        File.WriteAllText(Path.Combine(folder, "design-checks.json"),
            System.Text.Json.JsonSerializer.Serialize(evidence));
    }
}
