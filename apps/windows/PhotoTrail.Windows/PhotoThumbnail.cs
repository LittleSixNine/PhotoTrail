using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Automation;
using System.Windows.Data;

namespace PhotoTrail.Windows;

public sealed class PhotoThumbnail : Grid
{
    public static readonly DependencyProperty DocumentProperty=DependencyProperty.Register(nameof(Document),typeof(PhotoDocument),typeof(PhotoThumbnail),new PropertyMetadata(null,(d,e)=>((PhotoThumbnail)d).Refresh()));
    public PhotoDocument? Document{get=>(PhotoDocument?)GetValue(DocumentProperty);set=>SetValue(DocumentProperty,value);}
    public bool Strip{get;set;}
    public bool RenameResult{get;set;}
    readonly Image image=new(){Stretch=Stretch.Uniform};readonly TextBlock status=new(){Text=L10n.Text("准备缩略图"),TextWrapping=TextWrapping.Wrap,HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center,FontSize=11};CancellationTokenSource? request;int revision;
    MainWindow? owner;
    Grid? backplates;
    Border? countBadge;
    int lastCount=-1;
    internal void ShowSelectionCount(int count)
    {
        if(lastCount==count)return;
        lastCount=count;
        if(backplates is null)
        {
            backplates=new Grid{HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center,IsHitTestVisible=false};
            backplates.SetBinding(WidthProperty,new Binding(nameof(ActualWidth)){Source=image});
            backplates.SetBinding(HeightProperty,new Binding(nameof(ActualHeight)){Source=image});
            (double Angle,double X,double Y)[] layers=[(-2.3,-2,2),(1.8,2,-2),(-1.2,1,3),(0.8,-3,-2),(-0.5,3,1),(2.6,-1,2),(-1.7,2,-3)];
            foreach(var layer in layers)
            {
                var transform=new TransformGroup();
                transform.Children.Add(new RotateTransform(layer.Angle));
                transform.Children.Add(new TranslateTransform(layer.X,layer.Y));
                var plate=new Border{CornerRadius=new(5),BorderThickness=new(1),RenderTransformOrigin=new(.5,.5),RenderTransform=transform};
                plate.SetResourceReference(Border.BackgroundProperty,SystemColors.ControlBrushKey);
                plate.SetResourceReference(Border.BorderBrushProperty,SystemColors.ControlDarkDarkBrushKey);
                backplates.Children.Add(plate);
            }
            image.Margin=new(16);image.HorizontalAlignment=HorizontalAlignment.Center;image.VerticalAlignment=VerticalAlignment.Center;
            Children.Insert(0,backplates);
            countBadge=new Border{Child=new TextBlock{Foreground=Brushes.White},Background=Brushes.Black,CornerRadius=new(5),Padding=new(7,3,7,3),Margin=new(16),HorizontalAlignment=HorizontalAlignment.Right,VerticalAlignment=VerticalAlignment.Bottom,IsHitTestVisible=false};
            Children.Add(countBadge);
        }
        int shown=count<2?0:count==2?1:count<10?2:7;
        for(int i=0;i<backplates.Children.Count;i++)backplates.Children[i].Visibility=i<shown?Visibility.Visible:Visibility.Collapsed;
        ((TextBlock)countBadge!.Child).Text=L10n.Format("已选 {0} 张",count);
        AutomationProperties.SetName(countBadge,L10n.Format("已选择 {0} 张照片",count));
        countBadge.Visibility=count>0?Visibility.Visible:Visibility.Collapsed;
    }
    public PhotoThumbnail(){DataContextChanged+=(_,_)=>{if(RenameResult)Refresh();};Children.Add(image);Children.Add(status);Loaded+=(_,_)=>{owner=Window.GetWindow(this) as MainWindow;if(owner is not null)owner.ThumbnailsChanged+=Refresh;Refresh();};Unloaded+=(_,_)=>{if(owner is not null)owner.ThumbnailsChanged-=Refresh;owner=null;request?.Cancel();request?.Dispose();request=null;revision++;};SizeChanged+=(_,_)=>{if(Strip)Refresh();};}
    protected override void OnDpiChanged(DpiScale oldDpi,DpiScale newDpi){base.OnDpiChanged(oldDpi,newDpi);Refresh();}
    internal async void Refresh()
    {
        if(RenameResult && owner is not null)
        {
            var next=owner.RenameThumbnailDocument(DataContext);
            if(!ReferenceEquals(next,Document)){Document=next;return;}
        }
        if(Document is not {} document){request?.Cancel();revision++;image.Source=null;status.Visibility=Visibility.Collapsed;ToolTip=null;return;}
        if(!IsLoaded||Window.GetWindow(this) is not MainWindow window)return;
        request?.Cancel();request?.Dispose();request=new();var token=request.Token;var generation=++revision;var dpi=VisualTreeHelper.GetDpi(this).DpiScaleX;var pixels=ThumbnailLoader.Pixels(Strip?Math.Max(160,ActualWidth):80,dpi,Strip);image.Source=null;status.Visibility=Visibility.Visible;status.Text=L10n.Text("准备缩略图");
        try{var result=await window.LoadThumbnailAsync(document,pixels,dpi,false,token);if(!IsLoaded||token.IsCancellationRequested||generation!=revision||!ReferenceEquals(Document,document)||!window.ThumbnailConsumerCurrent(document))return;image.Source=result;status.Visibility=Visibility.Collapsed;ToolTip=$"{pixels} px · {dpi:F2}×";}
        catch(OperationCanceledException){}catch(Exception){if(IsLoaded&&!token.IsCancellationRequested&&generation==revision){status.Text=L10n.Text("预览不可用");ToolTip=status.Text;}}
    }
}
