#
# ReadAloud.Settings.ps1
# Panel de ajustes del reproductor: el boton de la tuerca. Lo carga
# read_aloud_daemon.ps1 despues de armar el reproductor, y usa sus variables
# ($ui, $settings, $paths, $engines, $qwenVoice...) y sus funciones.
#
# Lo que se cambia aqui se guarda solo en runtime\ajustes.json, que manda
# sobre config\settings.psd1 (Get-ReadAloudSettings). La apariencia y la
# lectura se aplican al momento. La voz, el rendimiento y la pausa entre
# frases van a los procesos de sintesis: se aplican al momento recargando esos
# procesos (Update-SynthSettings), sin reiniciar el lector.
#
# Este archivo va guardado con BOM: sin el, Windows PowerShell lo lee como
# ANSI y los acentos de los textos salen rotos.

$xamlAjustes = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Ajustes de Yomika-Voice"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" SizeToContent="WidthAndHeight" ResizeMode="NoResize">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="#E6E6EA"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Fondo" Background="{TemplateBinding Background}" CornerRadius="6"
                    BorderBrush="Transparent" BorderThickness="1" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Fondo" Property="BorderBrush" Value="#9AE6B4"/>
              </Trigger>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Fondo" Property="Background" Value="#2EFFFFFF"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Fondo" Property="Background" Value="#4DFFFFFF"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="Fondo" Property="Opacity" Value="0.45"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Clic en la barra, por encima o por debajo del pulgar: una pagina. -->
    <Style x:Key="TramoBarra" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RepeatButton">
            <Border Background="Transparent"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="6"/>
      <Setter Property="MinWidth" Value="6"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.DecreaseRepeatButton>
                <RepeatButton Style="{StaticResource TramoBarra}" Command="ScrollBar.PageUpCommand"/>
              </Track.DecreaseRepeatButton>
              <Track.IncreaseRepeatButton>
                <RepeatButton Style="{StaticResource TramoBarra}" Command="ScrollBar.PageDownCommand"/>
              </Track.IncreaseRepeatButton>
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb">
                      <Border Background="#55FFFFFF" CornerRadius="3"/>
                    </ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Seccion" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#9AE6B4"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Margin" Value="0,18,0,2"/>
    </Style>
    <Style x:Key="Valor" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#C8C8CC"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="TextAlignment" Value="Right"/>
      <Setter Property="Width" Value="52"/>
    </Style>
    <Style x:Key="Campo" TargetType="TextBox">
      <Setter Property="Background" Value="#14FFFFFF"/>
      <Setter Property="Foreground" Value="#E6E6EA"/>
      <Setter Property="CaretBrush" Value="#E6E6EA"/>
      <Setter Property="BorderBrush" Value="#26FFFFFF"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Padding" Value="6,4"/>
      <Setter Property="Margin" Value="0,0,0,2"/>
    </Style>
    <Style x:Key="Lista" TargetType="ListBox">
      <Setter Property="Background" Value="#14FFFFFF"/>
      <Setter Property="Foreground" Value="#E6E6EA"/>
      <Setter Property="BorderBrush" Value="#26FFFFFF"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Height" Value="150"/>
      <Setter Property="ItemContainerStyle">
        <Setter.Value>
          <Style TargetType="ListBoxItem">
            <Setter Property="FocusVisualStyle" Value="{DynamicResource MarcaFoco}"/>
            <Setter Property="Padding" Value="6,3"/>
            <Setter Property="Foreground" Value="#E6E6EA"/>
            <Setter Property="Template">
              <Setter.Value>
                <ControlTemplate TargetType="ListBoxItem">
                  <Border x:Name="Fondo" Background="Transparent" Padding="{TemplateBinding Padding}">
                    <ContentPresenter/>
                  </Border>
                  <ControlTemplate.Triggers>
                    <Trigger Property="IsMouseOver" Value="True">
                      <Setter TargetName="Fondo" Property="Background" Value="#26FFFFFF"/>
                    </Trigger>
                    <Trigger Property="IsSelected" Value="True">
                      <Setter TargetName="Fondo" Property="Background" Value="#334ADE80"/>
                    </Trigger>
                  </ControlTemplate.Triggers>
                </ControlTemplate>
              </Setter.Value>
            </Setter>
          </Style>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Nota" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#8A8A94"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="11.5"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="Margin" Value="0,0,0,2"/>
    </Style>
    <!-- El boton que abre otra pagina: una flecha a la derecha de su fila. -->
    <Style x:Key="Abre" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Content" Value="&#xE76C;"/>
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="Foreground" Value="#C8C8CC"/>
      <Setter Property="Padding" Value="9,7"/>
    </Style>

    <!-- Donde esta el foco del teclado, en lo que no es un boton. La marca de
         Windows es negra y punteada: sobre el fondo oscuro no se ve. -->
    <Style x:Key="MarcaFoco">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate>
            <Rectangle Stroke="#9AE6B4" StrokeThickness="1" RadiusX="4" RadiusY="4" Margin="-1"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="Slider">
      <Setter Property="FocusVisualStyle" Value="{StaticResource MarcaFoco}"/>
    </Style>

    <!-- El interruptor de un Si/No: un CheckBox con su grupo en Tag. -->
    <Style x:Key="Interruptor" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="Pista" Width="42" Height="22" CornerRadius="11" Background="#33FFFFFF"
                    BorderBrush="Transparent" BorderThickness="1">
              <Ellipse x:Name="Perilla" Width="14" Height="14" Margin="3,0" Fill="#E6E6EA" HorizontalAlignment="Left"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Pista" Property="Background" Value="#4DFFFFFF"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Pista" Property="Background" Value="#9AE6B4"/>
                <Setter TargetName="Perilla" Property="Fill" Value="#F71B1B1F"/>
                <Setter TargetName="Perilla" Property="HorizontalAlignment" Value="Right"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Pista" Property="BorderBrush" Value="#E6E6EA"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="Pista" Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Las listas, con los colores del tema: la de WPF viene clara. -->
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="#E6E6EA"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="ToolTipService.ShowOnDisabled" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBoxItem">
            <Border x:Name="Fondo" Background="Transparent" CornerRadius="4" Padding="8,5">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsSelected" Value="True">
                <Setter TargetName="Fondo" Property="Background" Value="#334ADE80"/>
                <Setter Property="Foreground" Value="#C6F6D5"/>
              </Trigger>
              <Trigger Property="IsHighlighted" Value="True">
                <Setter TargetName="Fondo" Property="Background" Value="#26FFFFFF"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.45"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="#E6E6EA"/>
      <Setter Property="BorderBrush" Value="#26FFFFFF"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="MinWidth" Value="130"/>
      <Setter Property="MaxWidth" Value="260"/>
      <Setter Property="MaxDropDownHeight" Value="280"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <ToggleButton Focusable="False" ClickMode="Press" BorderBrush="{TemplateBinding BorderBrush}"
                            IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                <ToggleButton.Template>
                  <ControlTemplate TargetType="ToggleButton">
                    <Border x:Name="Fondo" Background="#14FFFFFF" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6">
                      <TextBlock Text="&#xE70D;" FontFamily="Segoe MDL2 Assets" FontSize="9" Foreground="#C8C8CC"
                                 HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,9,0"/>
                    </Border>
                    <ControlTemplate.Triggers>
                      <Trigger Property="IsMouseOver" Value="True">
                        <Setter TargetName="Fondo" Property="Background" Value="#26FFFFFF"/>
                      </Trigger>
                    </ControlTemplate.Triggers>
                  </ControlTemplate>
                </ToggleButton.Template>
              </ToggleButton>
              <ContentPresenter Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"
                                Margin="10,5,28,6" VerticalAlignment="Center" IsHitTestVisible="False"/>
              <Popup x:Name="PART_Popup" IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" VerticalOffset="3"
                     AllowsTransparency="True" Focusable="False" PopupAnimation="None">
                <Border Background="#F81B1B1F" BorderBrush="#33FFFFFF" BorderThickness="1" CornerRadius="6" Padding="4"
                        MinWidth="{TemplateBinding ActualWidth}" MaxHeight="{TemplateBinding MaxDropDownHeight}">
                  <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                    <ItemsPresenter KeyboardNavigation.DirectionalNavigation="Contained"/>
                  </ScrollViewer>
                </Border>
              </Popup>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocusWithin" Value="True">
                <Setter Property="BorderBrush" Value="#9AE6B4"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.45"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Una categoria del menu de la izquierda. -->
    <Style x:Key="Categoria" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#E6E6EA"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="Fondo" Background="Transparent" BorderBrush="Transparent" BorderThickness="1" CornerRadius="6" Padding="10,7">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Fondo" Property="Background" Value="#14FFFFFF"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Fondo" Property="Background" Value="#334ADE80"/>
                <Setter Property="Foreground" Value="#C6F6D5"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Fondo" Property="BorderBrush" Value="#9AE6B4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Una fila de ajuste: el nombre (Header), su explicacion (HelpText, que
         tambien leen los lectores de pantalla) y a la derecha el control. Con
         Tag="oculta", el buscador la esconde sin tocar su Visibility, que es
         de quien decide si el equipo puede usarla. -->
    <Style x:Key="Fila" TargetType="HeaderedContentControl">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="HeaderedContentControl">
            <Border x:Name="Raiz" Background="Transparent" BorderBrush="#26FFFFFF" BorderThickness="0,0,0,1" Padding="0,9,0,10">
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <StackPanel x:Name="Textos" VerticalAlignment="Center" Margin="0,0,18,0">
                  <TextBlock Text="{Binding Header, RelativeSource={RelativeSource TemplatedParent}}" Foreground="#E6E6EA"
                             FontFamily="Segoe UI" FontSize="13" TextWrapping="Wrap"/>
                  <TextBlock x:Name="Ayuda" Text="{Binding Path=(AutomationProperties.HelpText), RelativeSource={RelativeSource TemplatedParent}}"
                             Foreground="#8A8A94" FontFamily="Segoe UI" FontSize="11.5" TextWrapping="Wrap" Margin="0,2,0,0"/>
                </StackPanel>
                <ContentPresenter Grid.Column="1" VerticalAlignment="Center" HorizontalAlignment="Right"/>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="AutomationProperties.HelpText" Value="">
                <Setter TargetName="Ayuda" Property="Visibility" Value="Collapsed"/>
              </Trigger>
              <Trigger Property="Tag" Value="oculta">
                <Setter TargetName="Raiz" Property="Visibility" Value="Collapsed"/>
              </Trigger>
              <!-- Solo los textos: el control ya se atenua en su estilo. -->
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="Textos" Property="Opacity" Value="0.45"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- La fila que lleva a otra pagina: se pulsa entera, no solo la flecha
         (el clic lo pasa Invoke-FilaAbre). -->
    <Style x:Key="FilaAbre" TargetType="HeaderedContentControl" BasedOn="{StaticResource Fila}">
      <Setter Property="Cursor" Value="Hand"/>
    </Style>
    <!-- Lo que no es un ajuste: explicaciones, listas y formularios. El
         buscador tambien lo esconde con Tag="oculta". -->
    <Style x:Key="Bloque" TargetType="ContentControl">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ContentControl">
            <Border x:Name="Raiz" Padding="0,6,0,6"><ContentPresenter/></Border>
            <ControlTemplate.Triggers>
              <Trigger Property="Tag" Value="oculta">
                <Setter TargetName="Raiz" Property="Visibility" Value="Collapsed"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Buscador" TargetType="TextBox">
      <Setter Property="Foreground" Value="#E6E6EA"/>
      <Setter Property="CaretBrush" Value="#E6E6EA"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="Fondo" Background="#14FFFFFF" BorderBrush="#26FFFFFF" BorderThickness="1" CornerRadius="6" Padding="6,6">
              <Grid>
                <TextBlock x:Name="Pista" Text="{Binding Path=(AutomationProperties.Name), RelativeSource={RelativeSource TemplatedParent}}"
                           Foreground="#B8B8BF" Margin="2,0,0,0" Visibility="Collapsed" IsHitTestVisible="False"/>
                <ScrollViewer x:Name="PART_ContentHost" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden"/>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="Text" Value="">
                <Setter TargetName="Pista" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Fondo" Property="BorderBrush" Value="#9AE6B4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Cuanto va de una descarga. -->
    <Style TargetType="ProgressBar">
      <Setter Property="Height" Value="4"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid>
              <Border x:Name="PART_Track" Background="#26FFFFFF" CornerRadius="2"/>
              <Border x:Name="PART_Indicator" Background="#9AE6B4" CornerRadius="2" HorizontalAlignment="Left"/>
            </Grid>
            <!-- Sin porcentaje, la barra entera late: llena y quieta parecia que ya habia terminado. -->
            <ControlTemplate.Triggers>
              <Trigger Property="IsIndeterminate" Value="True">
                <Trigger.EnterActions>
                  <BeginStoryboard x:Name="Late">
                    <Storyboard>
                      <DoubleAnimation Storyboard.TargetName="PART_Indicator" Storyboard.TargetProperty="Opacity"
                                       From="0.12" To="0.55" Duration="0:0:0.9" AutoReverse="True" RepeatBehavior="Forever"/>
                    </Storyboard>
                  </BeginStoryboard>
                </Trigger.EnterActions>
                <Trigger.ExitActions><StopStoryboard BeginStoryboardName="Late"/></Trigger.ExitActions>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

  </Window.Resources>

  <Border x:Name="Marco" Background="#F71B1B1F" BorderBrush="#33FFFFFF" BorderThickness="1" CornerRadius="10"
          Width="800" Height="600" Margin="12">
    <Border.Effect>
      <DropShadowEffect BlurRadius="16" ShadowDepth="2" Opacity="0.5" Color="#000000"/>
    </Border.Effect>
    <Grid>
      <Grid.ColumnDefinitions><ColumnDefinition Width="208"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

      <!-- El menu: nueve categorias y el buscador. -->
      <Border Background="#14FFFFFF" CornerRadius="9,0,0,9" Padding="10,12,10,10">
        <DockPanel>
          <Border x:Name="TituloMenu" DockPanel.Dock="Top" Background="Transparent" Cursor="SizeAll" Padding="10,2,0,10">
            <TextBlock Text="Ajustes" Foreground="#E6E6EA" FontFamily="Segoe UI" FontSize="16" FontWeight="SemiBold"/>
          </Border>
          <TextBox x:Name="Busqueda" DockPanel.Dock="Top" Style="{StaticResource Buscador}" AutomationProperties.Name="Buscar un ajuste" Margin="0,0,0,10"/>
          <TextBlock DockPanel.Dock="Bottom" Style="{StaticResource Nota}" Foreground="#B8B8BF" Text="Los cambios se guardan solos." Margin="10,8,0,0"/>
          <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
            <StackPanel x:Name="Menu">
              <RadioButton Style="{StaticResource Categoria}" GroupName="Paginas" Tag="apariencia" Content="Apariencia"/>
              <RadioButton Style="{StaticResource Categoria}" GroupName="Paginas" Tag="idiomas" Content="Idiomas y voces"/>
              <RadioButton Style="{StaticResource Categoria}" GroupName="Paginas" Tag="lectura" Content="Lectura"/>
              <RadioButton Style="{StaticResource Categoria}" GroupName="Paginas" Tag="traduccion" Content="Traducción"/>
              <RadioButton Style="{StaticResource Categoria}" GroupName="Paginas" Tag="diccionario" Content="Diccionario y Anki"/>
              <RadioButton Style="{StaticResource Categoria}" GroupName="Paginas" Tag="pronunciacion" Content="Pronunciación"/>
              <RadioButton Style="{StaticResource Categoria}" GroupName="Paginas" Tag="atajos" Content="Atajos de teclado"/>
              <RadioButton Style="{StaticResource Categoria}" GroupName="Paginas" Tag="equipo" Content="Modelos y equipo"/>
              <RadioButton Style="{StaticResource Categoria}" GroupName="Paginas" Tag="acerca" Content="Acerca de"/>
            </StackPanel>
          </ScrollViewer>
        </DockPanel>
      </Border>

      <DockPanel Grid.Column="1" Margin="24,12,8,12">
        <Grid x:Name="Titulo" DockPanel.Dock="Top" Background="Transparent" Cursor="SizeAll" Margin="0,0,6,6">
          <StackPanel HorizontalAlignment="Left" Margin="0,0,40,0">
            <Button x:Name="BtnVolver" Foreground="#9AE6B4" HorizontalAlignment="Left" Padding="4,2" Margin="-5,0,0,0" Visibility="Collapsed"/>
            <TextBlock x:Name="PaginaTitulo" Foreground="#E6E6EA" FontFamily="Segoe UI" FontSize="19" FontWeight="SemiBold" TextWrapping="Wrap"/>
          </StackPanel>
          <Button x:Name="Cerrar" Content="&#xE711;" FontFamily="Segoe MDL2 Assets" FontSize="11"
                  Width="26" Height="26" HorizontalAlignment="Right" VerticalAlignment="Top" Foreground="#C8C8CC" ToolTip="Cerrar"/>
        </Grid>

        <TextBlock x:Name="IdiomasNota" DockPanel.Dock="Top" Style="{StaticResource Nota}" Foreground="#E6E6EA" Margin="0,0,14,6" Visibility="Collapsed"/>

        <!-- Cada pagina es un panel que se muestra u oculta, sin sacarlo del
             arbol: asi el buscador y Get-NodosAjuste las ven todas. -->
        <ScrollViewer x:Name="Scroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
          <StackPanel x:Name="Paginas" Margin="0,0,14,8">
            <TextBlock x:Name="SinResultados" Style="{StaticResource Nota}" Text="No hay ningún ajuste con ese nombre." Visibility="Collapsed"/>

            <StackPanel x:Name="PagApariencia" Visibility="Collapsed">
              <TextBlock Style="{StaticResource Seccion}" Text="La aplicación"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Idioma de la aplicación"
                                      AutomationProperties.HelpText="El lector se reinicia para cambiar el idioma.">
                <ComboBox Tag="IdiomaUI">
                  <ComboBoxItem Tag="auto" Content="Automático"/>
                  <ComboBoxItem Tag="es" Content="Español (ES)"/>
                  <ComboBoxItem Tag="en" Content="English (EN)"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Tema">
                <ComboBox Tag="Tema">
                  <ComboBoxItem Tag="system" Content="Como Windows"/>
                  <ComboBoxItem Tag="dark" Content="Oscuro"/>
                  <ComboBoxItem Tag="light" Content="Claro"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Color de acento">
                <ComboBox Tag="Acento">
                  <ComboBoxItem Tag="green" Content="Verde"/>
                  <ComboBoxItem Tag="blue" Content="Azul"/>
                  <ComboBoxItem Tag="purple" Content="Violeta"/>
                  <ComboBoxItem Tag="pink" Content="Rosa"/>
                  <ComboBoxItem Tag="orange" Content="Naranja"/>
                  <ComboBoxItem Tag="red" Content="Rojo"/>
                  <ComboBoxItem Tag="teal" Content="Turquesa"/>
                  <ComboBoxItem Tag="yellow" Content="Amarillo"/>
                </ComboBox>
              </HeaderedContentControl>

              <TextBlock Style="{StaticResource Seccion}" Text="El reproductor"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Tamaño del reproductor">
                <ComboBox Tag="Escala">
                  <ComboBoxItem Tag="0.9" Content="90 %"/>
                  <ComboBoxItem Tag="1" Content="100 %"/>
                  <ComboBoxItem Tag="1.15" Content="115 %"/>
                  <ComboBoxItem Tag="1.3" Content="130 %"/>
                  <ComboBoxItem Tag="1.5" Content="150 %"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Ancho del reproductor"
                                      AutomationProperties.HelpText="También se cambia arrastrando los bordes del reproductor.">
                <StackPanel Orientation="Horizontal">
                  <Slider x:Name="PanelAncho" AutomationProperties.Name="Ancho del reproductor" Width="180" Maximum="1400" TickFrequency="10"
                          LargeChange="100" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center"/>
                  <TextBlock x:Name="PanelAnchoValor" Style="{StaticResource Valor}"/>
                </StackPanel>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Opacidad en reposo"
                                      AutomationProperties.HelpText="Al hacer clic sobre el reproductor se vuelve opaco del todo.">
                <StackPanel Orientation="Horizontal">
                  <Slider x:Name="Opacidad" AutomationProperties.Name="Opacidad en reposo" Width="180" Minimum="0.3" Maximum="1" TickFrequency="0.05"
                          LargeChange="0.1" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center"/>
                  <TextBlock x:Name="OpacidadValor" Style="{StaticResource Valor}"/>
                </StackPanel>
              </HeaderedContentControl>

              <TextBlock Style="{StaticResource Seccion}" Text="El panel de texto"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Panel de texto al aparecer">
                <ComboBox Tag="Panel">
                  <ComboBoxItem Tag="recordar" Content="Como lo dejé"/>
                  <ComboBoxItem Tag="abierto" Content="Abierto"/>
                  <ComboBoxItem Tag="cerrado" Content="Cerrado"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Alto del panel">
                <StackPanel Orientation="Horizontal">
                  <Slider x:Name="PanelAlto" AutomationProperties.Name="Alto del panel" Width="180" Minimum="80" Maximum="700" TickFrequency="10"
                          LargeChange="50" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center"/>
                  <TextBlock x:Name="PanelAltoValor" Style="{StaticResource Valor}"/>
                </StackPanel>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Letra del texto">
                <StackPanel Orientation="Horizontal">
                  <Slider x:Name="Fuente" AutomationProperties.Name="Letra del texto" Width="180" Minimum="10" Maximum="22" TickFrequency="1"
                          LargeChange="2" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center"/>
                  <TextBlock x:Name="FuenteValor" Style="{StaticResource Valor}"/>
                </StackPanel>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Resaltar la palabra que se lee"
                                      AutomationProperties.HelpText="Se calcula por lo que dura el audio: puede ir una palabra por delante o por detrás.">
                <CheckBox Style="{StaticResource Interruptor}" Tag="Palabra"/>
              </HeaderedContentControl>
            </StackPanel>

            <StackPanel x:Name="PagIdiomas" Visibility="Collapsed">
              <TextBlock Style="{StaticResource Seccion}" Text="Tus idiomas"/>
              <!-- Una fila por idioma instalado (Update-IdiomasVoces), que abre
                   su pagina: la voz, su nombre y quitarlo. -->
              <StackPanel x:Name="IdiomasFilas"/>
              <HeaderedContentControl x:Name="AgregarIdiomaFila" Style="{StaticResource Fila}" Header="Agregar idioma"
                                      AutomationProperties.HelpText="Baja su voz básica, su traducción y su diccionario.">
                <Button x:Name="BtnAgregarIdioma" Content="Elegir..." Padding="12,5" Background="#14FFFFFF"/>
              </HeaderedContentControl>
              <ContentControl x:Name="IdiomasNuevosBloque" Style="{StaticResource Bloque}" Visibility="Collapsed">
                <StackPanel x:Name="IdiomasNuevos"/>
              </ContentControl>
              <ContentControl Style="{StaticResource Bloque}">
                <TextBlock x:Name="MotorNota" Style="{StaticResource Nota}"/>
              </ContentControl>

              <TextBlock Style="{StaticResource Seccion}" Text="Entre idiomas"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Idioma principal (traducción y diccionario)">
                <ComboBox Tag="Principal">
                  <ComboBoxItem Tag="auto" Content="Como la aplicación"/>
                  <ComboBoxItem Tag="es" Content="Español (ES)"/>
                  <ComboBoxItem Tag="en" Content="English (EN)"/>
                </ComboBox>
              </HeaderedContentControl>
              <!-- Con solo espanol e ingles el segundo es el otro de los dos. -->
              <HeaderedContentControl x:Name="SegundoFila" Style="{StaticResource Fila}" Header="Segundo idioma (si el texto ya está en el principal)" Visibility="Collapsed">
                <ComboBox Tag="Segundo">
                  <ComboBoxItem Tag="auto" Content="Automático"/>
                  <ComboBoxItem Tag="es" Content="Español (ES)"/>
                  <ComboBoxItem Tag="en" Content="English (EN)"/>
                </ComboBox>
              </HeaderedContentControl>

              <TextBlock Style="{StaticResource Seccion}" Text="Más voces"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Agregar una voz desde un archivo"
                                      AutomationProperties.HelpText="Puedes agregar una voz de Piper (.onnx) o de Qwen3-TTS (ajuste.json) que hayas bajado. Solo se aceptan archivos de datos, que no ejecutan código.">
                <Button x:Name="BtnAgregarVoz" Content="Elegir..." Padding="12,5" Background="#14FFFFFF"/>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="CrearVozFila" Style="{StaticResource FilaAbre}" Header="Crear una voz desde una grabación"
                                      AutomationProperties.HelpText="De 10 a 30 segundos, sin entrenar nada. Necesita Qwen3-TTS.">
                <Button x:Name="BtnCrearVoz" Style="{StaticResource Abre}"/>
              </HeaderedContentControl>
              <!-- Crea tu propia voz (1.5.2): la guia para desarrolladores, de
                   entrenarla a dejarla leyendo aqui (docs\voz-personalizada.md). -->
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Crea tu propia voz"
                                      AutomationProperties.HelpText="La que se entrena con tus grabaciones. Necesita una tarjeta NVIDIA de 8 GB y algo de práctica con la consola.">
                <Button x:Name="BtnVozPropia" Content="Abrir la guía" Padding="12,5" Background="#14FFFFFF"
                        ToolTip="Abre la guía para desarrolladores en GitHub"/>
              </HeaderedContentControl>
            </StackPanel>

            <!-- La pagina de un idioma: la arma Update-PaginaIdioma. -->
            <StackPanel x:Name="PagIdioma" Visibility="Collapsed"/>

            <StackPanel x:Name="PagCrearVoz" Visibility="Collapsed">
              <TextBlock Style="{StaticResource Nota}" Text="Graba de 10 a 30 segundos de una sola persona, sin música ni ruido. La voz imita su timbre; no hay que entrenar nada."/>
              <HeaderedContentControl x:Name="VozGrabacionFila" Style="{StaticResource Fila}" Header="Grabación">
                <Button x:Name="BtnVozGrabacion" Content="Elegir la grabación" Padding="12,5" Background="#14FFFFFF"/>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Nombre de la voz">
                <TextBox x:Name="VozNombre" Style="{StaticResource Campo}" MaxLength="40" Width="220"
                         AutomationProperties.Name="Nombre de la voz"/>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Idioma de la grabación">
                <ComboBox x:Name="VozIdiomas"/>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Modelo">
                <ComboBox x:Name="VozModelo" SelectedIndex="0">
                  <ComboBoxItem Tag="nuestro" Content="Qwen3-TTS de Yomika-Voice"/>
                  <ComboBoxItem Tag="otro" Content="Otro que descargué"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="VozModeloFila" Style="{StaticResource Fila}" Header="Carpeta del modelo" Visibility="Collapsed"
                                      AutomationProperties.HelpText="Sirve un Qwen3-TTS Base en formato .safetensors: elige el config.json de su carpeta. En la tarjeta cabe un modelo: las voces de otro se leen con Piper.">
                <StackPanel>
                  <Button x:Name="BtnVozModelo" Content="Elegir el config.json del modelo" Padding="12,5" Background="#14FFFFFF"/>
                  <TextBlock x:Name="VozModeloNota" Style="{StaticResource Nota}" MaxWidth="220" Visibility="Collapsed"/>
                </StackPanel>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Es mi voz, o tengo permiso para usarla">
                <CheckBox x:Name="VozPermiso" Style="{StaticResource Interruptor}"/>
              </HeaderedContentControl>
              <Button x:Name="BtnVozCrear" Content="Crear la voz" Padding="14,6" Margin="0,14,0,0" IsEnabled="False"
                      HorizontalAlignment="Left" Background="#333B82F6"/>
            </StackPanel>

            <StackPanel x:Name="PagLectura" Visibility="Collapsed">
              <TextBlock Style="{StaticResource Seccion}" Text="Ritmo"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Pausa entre frases"
                                      AutomationProperties.HelpText="Los cambios de pausa se notan desde la próxima lectura.">
                <StackPanel Orientation="Horizontal">
                  <Slider x:Name="PausaFrase" AutomationProperties.Name="Pausa entre frases" Width="180" Minimum="0" Maximum="1" TickFrequency="0.02"
                          LargeChange="0.1" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center"/>
                  <TextBlock x:Name="PausaFraseValor" Style="{StaticResource Valor}"/>
                </StackPanel>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Pausa entre párrafos">
                <StackPanel Orientation="Horizontal">
                  <Slider x:Name="PausaParrafo" AutomationProperties.Name="Pausa entre párrafos" Width="180" Minimum="0" Maximum="1.5" TickFrequency="0.05"
                          LargeChange="0.15" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center"/>
                  <TextBlock x:Name="PausaParrafoValor" Style="{StaticResource Valor}"/>
                </StackPanel>
              </HeaderedContentControl>
              <TextBlock Style="{StaticResource Seccion}" Text="Lo que se lee"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Leer tablas y diagramas"
                                      AutomationProperties.HelpText="Apagado, se saltan. Si seleccionas solo la tabla, se lee.">
                <CheckBox Style="{StaticResource Interruptor}" Tag="Tablas"/>
              </HeaderedContentControl>
              <TextBlock Style="{StaticResource Seccion}" Text="Los botones"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Salto de los botones de retroceder y avanzar">
                <ComboBox Tag="Salto">
                  <ComboBoxItem Tag="5" Content="5 s"/>
                  <ComboBoxItem Tag="10" Content="10 s"/>
                  <ComboBoxItem Tag="15" Content="15 s"/>
                  <ComboBoxItem Tag="30" Content="30 s"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Cerrar el reproductor al terminar una lectura"
                                      AutomationProperties.HelpText="También se cambia con el alfiler del reproductor.">
                <CheckBox Style="{StaticResource Interruptor}" Tag="Cerrar"/>
              </HeaderedContentControl>
              <TextBlock Style="{StaticResource Seccion}" Text="El idioma"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Idioma si el texto es corto o ambiguo">
                <ComboBox Tag="Idioma">
                  <ComboBoxItem Tag="es" Content="Español"/>
                  <ComboBoxItem Tag="en" Content="Inglés"/>
                </ComboBox>
              </HeaderedContentControl>
            </StackPanel>

            <StackPanel x:Name="PagTraduccion" Visibility="Collapsed">
              <ContentControl Style="{StaticResource Bloque}">
                <StackPanel>
                  <TextBlock x:Name="TraduccionNota" Style="{StaticResource Nota}"/>
                  <Button x:Name="BtnTradDescargas" Content="Descargas y reparación" Padding="12,5" Margin="0,8,0,0" Visibility="Collapsed"
                          HorizontalAlignment="Left" Background="#333B82F6"/>
                </StackPanel>
              </ContentControl>
              <TextBlock Style="{StaticResource Seccion}" Text="Traducir"/>
              <HeaderedContentControl x:Name="TraducirFila" Style="{StaticResource Fila}" Header="Traducción rápida">
                <CheckBox Style="{StaticResource Interruptor}" Tag="Traducir"/>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="TradCalidadFila" Style="{StaticResource Fila}" Header="Calidad de la traducción"
                                      AutomationProperties.HelpText="Básica traduce al instante y literal; Alta usa un modelo de lenguaje, más natural, que tarda uno o dos segundos más.">
                <ComboBox Tag="TradCalidad">
                  <ComboBoxItem Tag="auto" Content="Automática" ToolTip="La mejor que cabe en el equipo en ese momento"/>
                  <ComboBoxItem x:Name="TradBasica" Tag="basic" Content="Básica"/>
                  <ComboBoxItem x:Name="TradAlta" Tag="high" Content="Alta"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="AgregarAltaFila" Style="{StaticResource Fila}" Header="Agregar la calidad Alta" Visibility="Collapsed"
                                      AutomationProperties.HelpText="Un modelo de lenguaje que traduce más natural y corre en este equipo.">
                <Button x:Name="BtnAgregarAlta" Content="Descargar" Padding="12,5" Background="#333B82F6"/>
              </HeaderedContentControl>
              <TextBlock Style="{StaticResource Seccion}" Text="En el reproductor"/>
              <HeaderedContentControl x:Name="TradRevisionFila" Style="{StaticResource Fila}" Header="Si la traducción es dudosa"
                                      AutomationProperties.HelpText="Si cambia una cifra o falta una negación o parte del texto, se conserva el original. Se aplica en la próxima lectura.">
                <ComboBox Tag="TradRevision">
                  <ComboBoxItem Tag="A2" Content="Mejor traducción con aviso"/>
                  <ComboBoxItem Tag="A1" Content="Original con aviso"/>
                  <ComboBoxItem Tag="B" Content="Pausar y preguntar"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="TradAvisoFila" Style="{StaticResource Fila}" Header="Aviso sonoro de traducción dudosa">
                <CheckBox Style="{StaticResource Interruptor}" Tag="TradAviso"/>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="TradGlosarioFila" Style="{StaticResource Fila}" Header="Nombres y correcciones"
                                      AutomationProperties.HelpText="Uno por línea, hasta 32: un nombre que no se traduce, o «término = traducción», con la traducción en tu idioma principal. Se guardan en este equipo y se aplican en la próxima lectura. Quita la línea y guarda para deshacerla.">
                <StackPanel Width="220">
                  <TextBox x:Name="TradGlosario" AutomationProperties.Name="Nombres y correcciones" Style="{StaticResource Campo}"
                           AcceptsReturn="True" MinLines="2" MaxLines="4" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto"/>
                  <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                    <Button x:Name="TradDeshacer" Content="Deshacer" Padding="12,5" Margin="0,0,6,0" IsEnabled="False"/>
                    <Button x:Name="TradGuardar" Content="Guardar" Padding="12,5" Background="#333B82F6"/>
                  </StackPanel>
                  <TextBlock x:Name="TradGlosarioEstado" TextWrapping="Wrap" Foreground="#E6E6EA" FontSize="12"/>
                </StackPanel>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="TradSubtitulosFila" Style="{StaticResource Fila}" Header="Modo subtítulos"
                                      AutomationProperties.HelpText="Lee el original con la voz de su idioma y pone la traducción debajo de cada frase. También se cambia con el botón de subtítulos del reproductor.">
                <CheckBox Style="{StaticResource Interruptor}" Tag="TradPractica"/>
              </HeaderedContentControl>
              <!-- La marca del texto pequeno (1.5.3): TranslateMarkOther. -->
              <HeaderedContentControl x:Name="TradMarcaFila" Style="{StaticResource Fila}" Header="Marcar en la otra versión lo que se lee"
                                      AutomationProperties.HelpText="Con el color de acento, en el texto pequeño. Siempre: las frases cortas enteras y, en las largas, la parte que va sonando. Automático: solo las frases largas.">
                <ComboBox Tag="TradMarca">
                  <ComboBoxItem Tag="auto" Content="Automático"/>
                  <ComboBoxItem Tag="always" Content="Siempre"/>
                  <ComboBoxItem Tag="never" Content="Nunca"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Cerrar el reproductor al terminar una traducción"
                                      AutomationProperties.HelpText="También se cambia con el alfiler del reproductor.">
                <CheckBox Style="{StaticResource Interruptor}" Tag="CerrarTrad"/>
              </HeaderedContentControl>
            </StackPanel>

            <StackPanel x:Name="PagDiccionario" Visibility="Collapsed">
              <ContentControl x:Name="DicFaltaBloque" Style="{StaticResource Bloque}">
                <StackPanel>
                  <TextBlock Style="{StaticResource Nota}" Text="El diccionario del panel no está instalado."/>
                  <Button x:Name="BtnDicDescargas" Content="Descargas y reparación" Padding="12,5" Margin="0,8,0,0"
                          HorizontalAlignment="Left" Background="#333B82F6"/>
                </StackPanel>
              </ContentControl>
              <TextBlock Style="{StaticResource Seccion}" Text="El diccionario"/>
              <HeaderedContentControl x:Name="DicPanelFila" Style="{StaticResource Fila}" Header="Diccionario en el panel" Visibility="Collapsed"
                                      AutomationProperties.HelpText="Ctrl+clic en una palabra del panel, o clic derecho y «Buscar» (también con 2 a 6 palabras seleccionadas, como «give up»).">
                <CheckBox Style="{StaticResource Interruptor}" Tag="DicPanel"/>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="DicMostrarFila" Style="{StaticResource Fila}" Header="Al leer sin traducir, mostrar" Visibility="Collapsed"
                                      AutomationProperties.HelpText="Qué sale arriba en la ventana de la palabra. Con una traducción en el panel salen siempre las dos.">
                <ComboBox Tag="DicMostrar">
                  <ComboBoxItem Tag="both" Content="Definición y traducción"/>
                  <ComboBoxItem Tag="definition" Content="Solo la definición"/>
                  <ComboBoxItem Tag="translation" Content="Solo la traducción"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="DicPropioFila" Style="{StaticResource Fila}" Header="Definiciones en español" Visibility="Collapsed"
                                      AutomationProperties.HelpText="Para las palabras en español, su definición en español (Wikcionario). Apagado, la de su traducción al inglés.">
                <CheckBox Style="{StaticResource Interruptor}" Tag="DicPropio"/>
              </HeaderedContentControl>
              <TextBlock Style="{StaticResource Seccion}" Text="Anki"/>
              <HeaderedContentControl x:Name="AnkiFila" Style="{StaticResource Fila}" Header="Archivo para Anki" Visibility="Collapsed">
                <StackPanel Orientation="Horizontal">
                  <Button x:Name="BtnAnkiCambiar" Content="Cambiar..." Padding="12,5" Margin="0,0,6,0" Background="#14FFFFFF"/>
                  <Button x:Name="BtnAnkiAbrir" Content="Abrir la carpeta" Padding="12,5" Background="#14FFFFFF"/>
                </StackPanel>
              </HeaderedContentControl>
              <ContentControl x:Name="AnkiNotaBloque" Style="{StaticResource Bloque}" Visibility="Collapsed">
                <TextBlock Style="{StaticResource Nota}" Text="«Guardar», en la ventana del diccionario, agrega la palabra a ese archivo CSV para importarlo en Anki."/>
              </ContentControl>
            </StackPanel>

            <StackPanel x:Name="PagPronunciacion" Visibility="Collapsed">
              <ContentControl Style="{StaticResource Bloque}">
                <TextBlock Style="{StaticResource Nota}"
                           Text="Aquí está todo lo que cambia cómo suenan las palabras: el diccionario de fábrica y tus correcciones. Elige el idioma del texto y la voz que quieres afinar, busca la palabra (o escribe una nueva), cámbiala y pulsa Probar. Guardar la aplica a la lectura siguiente."/>
              </ContentControl>
              <TextBlock Style="{StaticResource Seccion}" Text="Buscar una palabra"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Idioma del texto">
                <ComboBox Tag="DicIdioma">
                  <ComboBoxItem Tag="es" Content="Español"/>
                  <ComboBoxItem Tag="en" Content="Inglés"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="DicMotorFila" Style="{StaticResource Fila}" Header="Voz que se afina">
                <ComboBox Tag="DicMotor">
                  <ComboBoxItem Tag="piper" Content="Piper"/>
                  <ComboBoxItem Tag="qwen" Content="Voz propia"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Buscar">
                <TextBox x:Name="DicBuscar" AutomationProperties.Name="Buscar" Style="{StaticResource Campo}" Width="260"/>
              </HeaderedContentControl>
              <ContentControl Style="{StaticResource Bloque}">
                <StackPanel>
                  <ListBox x:Name="DicLista" AutomationProperties.Name="Palabras del diccionario" Style="{StaticResource Lista}"/>
                  <TextBlock x:Name="DicConteo" Style="{StaticResource Nota}" Margin="0,4,0,0"/>
                </StackPanel>
              </ContentControl>
              <TextBlock Style="{StaticResource Seccion}" Text="Cambiarla"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Palabra">
                <TextBox x:Name="TerminoPalabra" AutomationProperties.Name="Palabra" Style="{StaticResource Campo}" Width="260"/>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="TerminoDiceFila" Style="{StaticResource Fila}" Header="Cómo se dice">
                <TextBox x:Name="TerminoDice" AutomationProperties.Name="Cómo se dice" Style="{StaticResource Campo}" Width="260"/>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="TerminoFila" Style="{StaticResource Fila}" Header="Probar, guardar o quitar">
                <StackPanel Orientation="Horizontal">
                  <Button x:Name="BtnTerminoProbar" Content="Probar" Padding="12,5" Margin="0,0,6,0" Background="#14FFFFFF"/>
                  <Button x:Name="BtnTerminoGuardar" Content="Guardar" Padding="12,5" Margin="0,0,6,0" Background="#333B82F6"/>
                  <Button x:Name="BtnTerminoQuitar" Content="Quitar el mío" Padding="12,5" Background="#14FFFFFF"
                          ToolTip="Quita tu corrección y vuelve a la del diccionario de fábrica; si la palabra era solo tuya, la borra"/>
                </StackPanel>
              </HeaderedContentControl>
            </StackPanel>

            <StackPanel x:Name="PagAtajos" Visibility="Collapsed">
              <ContentControl Style="{StaticResource Bloque}">
                <StackPanel>
                  <TextBlock Style="{StaticResource Nota}"
                             Text="Haz clic en un atajo y pulsa la combinación nueva (Esc cancela, Supr lo desactiva). Se aplica al momento."/>
                  <TextBlock x:Name="AtajosAviso" Style="{StaticResource Nota}" Foreground="#F6C177"
                             Visibility="Collapsed" Margin="0,4,0,0"/>
                </StackPanel>
              </ContentControl>
              <StackPanel x:Name="AtajosFilas"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Restablecer atajos" AutomationProperties.HelpText="Vuelve a los atajos de fábrica">
                <Button x:Name="BtnAtajosRestablecer" Content="Restablecer" Padding="12,5" Background="#14FFFFFF"/>
              </HeaderedContentControl>
            </StackPanel>

            <StackPanel x:Name="PagEquipo" Visibility="Collapsed">
              <TextBlock Style="{StaticResource Seccion}" Text="Cuánto del equipo se usa"/>
              <HeaderedContentControl x:Name="PerfilFila" Style="{StaticResource Fila}" Header="Perfil del equipo"
                                      AutomationProperties.HelpText="Decide cuánta memoria, procesador y tarjeta gráfica puede usar Yomika-Voice. No cierra tus programas.">
                <ComboBox Tag="Perfil">
                  <ComboBoxItem Tag="auto" Content="Automático"/>
                  <ComboBoxItem Tag="limited" Content="Equipo limitado"/>
                  <ComboBoxItem Tag="balanced" Content="Equilibrado"/>
                  <ComboBoxItem Tag="maximum" Content="Máximo"/>
                </ComboBox>
              </HeaderedContentControl>
              <ContentControl Style="{StaticResource Bloque}">
                <TextBlock x:Name="PerfilNota" Style="{StaticResource Nota}"/>
              </ContentControl>
              <HeaderedContentControl x:Name="AnticipadaFila" Style="{StaticResource Fila}" Header="Generación anticipada"
                                      AutomationProperties.HelpText="Cuánto audio se prepara por delante de lo que suena, también en pausa. Más permite saltar sin esperar; menos gasta menos procesador, batería y disco.">
                <ComboBox Tag="Anticipada">
                  <ComboBoxItem Tag="auto" Content="Automática"/>
                  <ComboBoxItem Tag="full" Content="Completa"/>
                  <ComboBoxItem Tag="balanced" Content="Equilibrada (unos 15 min)"/>
                  <ComboBoxItem Tag="limited" Content="Limitada (unos 3 min)"/>
                  <ComboBoxItem Tag="demand" Content="Bajo demanda (unos 30 s)"/>
                </ComboBox>
              </HeaderedContentControl>
              <ContentControl Style="{StaticResource Bloque}">
                <TextBlock x:Name="AnticipadaNota" Style="{StaticResource Nota}"/>
              </ContentControl>
              <HeaderedContentControl x:Name="MuestraFila" Style="{StaticResource Fila}" Header="Muestra corta"
                                      AutomationProperties.HelpText="Una frase con la voz que leería ahora. Si hay una lectura, se pausa y sigue después.">
                <Button x:Name="BtnMuestra" Content="Escuchar" Padding="12,5" Background="#14FFFFFF"/>
              </HeaderedContentControl>

              <TextBlock Style="{StaticResource Seccion}" Text="Lo instalado"/>
              <HeaderedContentControl x:Name="DescargasFila" Style="{StaticResource FilaAbre}" Header="Descargas y reparación"
                                      AutomationProperties.HelpText="Qué hay instalado, qué falta y cuánto ocupa.">
                <Button x:Name="BtnDescargas" Style="{StaticResource Abre}"/>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="MedirFila" Style="{StaticResource Fila}" Header="Medir este equipo">
                <Button x:Name="BtnMedir" Content="Medir" Padding="12,5" Background="#14FFFFFF"
                        ToolTip="Prueba de uno o dos minutos que mide cuánto tardan las voces de Piper frente a lo que dura su audio, y cada traductor que cabe en este equipo, para que Automática elija mejor. Usa el procesador y la tarjeta mientras tanto."/>
              </HeaderedContentControl>

              <TextBlock Style="{StaticResource Seccion}" Text="Las voces"/>
              <!-- Una voz que en este equipo tarda mas que su audio
                   (runtime\voces_equipo.json, de la instalacion o de Medir este
                   equipo): la lectura espera entre frases. -->
              <HeaderedContentControl x:Name="VozLentaFila" Style="{StaticResource Fila}" Header="Usar la voz más rápida" Visibility="Collapsed">
                <Button x:Name="BtnVozRapida" Content="Usar" Padding="12,5" Background="#333B82F6"/>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="VozBasicaFila" Style="{StaticResource Fila}" Header="Voz sin tarjeta gráfica">
                <ComboBox Tag="VozBasica">
                  <ComboBoxItem Tag="auto" Content="Automática"/>
                  <ComboBoxItem Tag="kokoro" Content="Kokoro (más natural)"/>
                  <ComboBoxItem Tag="piper" Content="Piper (más ligera)"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="RendimientoFila" Style="{StaticResource Fila}" Header="Rendimiento">
                <ComboBox Tag="Rendimiento">
                  <ComboBoxItem Tag="rapido" Content="Rápido"/>
                  <ComboBoxItem Tag="ahorro" Content="Ahorro de recursos"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="MinutosFila" Style="{StaticResource Fila}" Header="Liberar la voz tras este tiempo sin leer">
                <ComboBox Tag="Minutos">
                  <ComboBoxItem Tag="2" Content="2 min"/>
                  <ComboBoxItem Tag="5" Content="5 min"/>
                  <ComboBoxItem Tag="10" Content="10 min"/>
                  <ComboBoxItem Tag="30" Content="30 min"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Si la voz de Qwen3-TTS aún está cargando"
                                      AutomationProperties.HelpText="Cargar la voz de Qwen3-TTS tarda de 15 a 50 s al abrir Yomika-Voice. Con Piper mientras tanto, la lectura empieza enseguida pero las primeras frases suenan con otra voz.">
                <ComboBox Tag="EsperaQwen">
                  <ComboBoxItem Tag="6" Content="Leer con Piper mientras tanto"/>
                  <ComboBoxItem Tag="120" Content="Esperar a esa voz"/>
                </ComboBox>
              </HeaderedContentControl>

              <TextBlock Style="{StaticResource Seccion}" Text="La tarjeta gráfica"/>
              <HeaderedContentControl x:Name="TradPrioridadFila" Style="{StaticResource Fila}" Header="Prioridad de la tarjeta gráfica"
                                      AutomationProperties.HelpText="La voz propia y el mejor traductor no caben juntos en la tarjeta. Con Voz propia se traduce con lo que quepa a su lado; con Traductor la voz propia cede la tarjeta y se lee con Piper; Automática elige lo más equilibrado.">
                <ComboBox Tag="TradPrioridad">
                  <ComboBoxItem Tag="auto" Content="Automática"/>
                  <ComboBoxItem Tag="voice" Content="Voz propia"/>
                  <ComboBoxItem Tag="translation" Content="Traductor"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="TradVueltaFila" Style="{StaticResource Fila}" Header="Volver sola a la voz propia"
                                      AutomationProperties.HelpText="Nunca vuelve a mitad de una lectura. También se vuelve a mano desde el reproductor o la bandeja.">
                <CheckBox Style="{StaticResource Interruptor}" Tag="TradVuelta"/>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="TradMinutosFila" Style="{StaticResource Fila}" Header="Tras este tiempo sin traducir">
                <ComboBox Tag="TradMinutos">
                  <ComboBoxItem Tag="5" Content="5 min"/>
                  <ComboBoxItem Tag="10" Content="10 min"/>
                  <ComboBoxItem Tag="15" Content="15 min"/>
                  <ComboBoxItem Tag="30" Content="30 min"/>
                </ComboBox>
              </HeaderedContentControl>

              <TextBlock Style="{StaticResource Seccion}" Text="El traductor"/>
              <HeaderedContentControl x:Name="TradModeloFila" Style="{StaticResource Fila}" Header="Modelo del traductor">
                <ComboBox Tag="TradModelo">
                  <ComboBoxItem Tag="" Content="Automático"/>
                </ComboBox>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="TradDondeFila" Style="{StaticResource Fila}" Header="Dónde corre el modelo">
                <ComboBox Tag="TradDonde">
                  <ComboBoxItem Tag="auto" Content="Automático"/>
                  <ComboBoxItem x:Name="TradDondeGpu" Tag="gpu" Content="Tarjeta gráfica"/>
                  <ComboBoxItem Tag="cpu" Content="Procesador"/>
                </ComboBox>
              </HeaderedContentControl>
            </StackPanel>

            <StackPanel x:Name="PagDescargas" Visibility="Collapsed">
              <ContentControl Style="{StaticResource Bloque}">
                <TextBlock Style="{StaticResource Nota}" Text="Cada pieza se baja de su origen y se comprueba con su suma SHA-256 antes de usarla. Mientras baja puedes seguir leyendo."/>
              </ContentControl>
              <!-- El avance o el resultado de lo ultimo que se pidio. -->
              <ContentControl x:Name="AvanceBloque" Style="{StaticResource Bloque}" Visibility="Collapsed">
                <StackPanel>
                  <TextBlock x:Name="AvanceTexto" Style="{StaticResource Nota}" Foreground="#E6E6EA" Margin="0,0,0,4"/>
                  <DockPanel x:Name="AvanceFila">
                    <Button x:Name="BtnAvanceCancelar" DockPanel.Dock="Right" Content="Cancelar" Padding="12,4" Margin="12,0,0,0" Background="#14FFFFFF"/>
                    <ProgressBar x:Name="AvanceBarra" Maximum="100" VerticalAlignment="Center" AutomationProperties.Name="Avance"/>
                  </DockPanel>
                </StackPanel>
              </ContentControl>
              <!-- Una fila por pieza: la arma Update-Descargas. -->
              <StackPanel x:Name="DescargasFilas"/>
              <HeaderedContentControl x:Name="RepararFila" Style="{StaticResource Fila}" Header="Comprobar y reparar"
                                      AutomationProperties.HelpText="Revisa lo instalado, archivo por archivo, y vuelve a bajar solo lo dañado.">
                <Button x:Name="BtnReparar" Content="Comprobar" Padding="12,5" Background="#14FFFFFF"/>
              </HeaderedContentControl>
            </StackPanel>

            <StackPanel x:Name="PagAcerca" Visibility="Collapsed">
              <TextBlock Style="{StaticResource Seccion}" Text="Esta versión"/>
              <HeaderedContentControl x:Name="VersionFila" Style="{StaticResource Fila}" Header="Yomika-Voice" AutomationProperties.HelpText="by DuqueOM">
                <Button x:Name="BtnActualizar" Content="Buscar actualizaciones" Padding="12,5" Background="#14FFFFFF"
                        ToolTip="Consulta GitHub solo ahora; Yomika-Voice no consulta nada por su cuenta"/>
              </HeaderedContentControl>
              <ContentControl x:Name="ActualizarBloque" Style="{StaticResource Bloque}" Visibility="Collapsed">
                <StackPanel>
                  <TextBlock x:Name="ActualizarNota" Style="{StaticResource Nota}" Foreground="#E6E6EA"/>
                  <Button x:Name="BtnInstalarUpdate" Content="Descargar e instalar" Padding="12,5" Margin="0,6,0,0"
                          HorizontalAlignment="Left" Background="#333B82F6" Visibility="Collapsed"/>
                </StackPanel>
              </ContentControl>
              <!-- Actualizar solo (1.5.4): UpdateAuto. Con No, el aviso de antes
                   (UpdateCheck); Update-ActualizarFila lo muestra u oculta. -->
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Actualizar solo"
                                      AutomationProperties.HelpText="Al abrir Yomika-Voice (y una vez al día) busca una versión nueva en GitHub; si la hay, la baja, comprueba su suma SHA-256 y la instala cuando no estás leyendo: Yomika-Voice se cierra y vuelve a abrirse solo. Tus ajustes se conservan. La consulta no incluye tu texto ni el audio.">
                <CheckBox Style="{StaticResource Interruptor}" Tag="ActualizarSolo"/>
              </HeaderedContentControl>
              <HeaderedContentControl x:Name="AvisoUpdateFila" Style="{StaticResource Fila}" Header="Avisarme cuando haya una versión nueva"
                                      AutomationProperties.HelpText="Consulta GitHub una vez al día sin enviar tu texto ni el audio. Solo avisa. Desactiva este aviso para detener las consultas automáticas.">
                <CheckBox Style="{StaticResource Interruptor}" Tag="AvisoUpdate"/>
              </HeaderedContentControl>

              <TextBlock Style="{StaticResource Seccion}" Text="Ayuda"/>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Guía de uso" AutomationProperties.HelpText="Cómo se usa Yomika-Voice, paso a paso (en GitHub)">
                <Button x:Name="BtnGuia" Content="Abrir la guía" Padding="12,5" Background="#14FFFFFF"/>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Copiar diagnóstico"
                                      AutomationProperties.HelpText="Copia un resumen (versión, motores, atajos y registro) para pegarlo en una incidencia">
                <Button x:Name="BtnDiagnostico" Content="Copiar" Padding="12,5" Background="#14FFFFFF"/>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Abrir GitHub"
                                      AutomationProperties.HelpText="Gratis y de código abierto. ¿Encontraste un error o tienes una idea? Abre una incidencia en GitHub o escribe a duqueortegamutis@gmail.com.">
                <Button x:Name="BtnGitHub" Content="Abrir" Padding="12,5" Background="#14FFFFFF"/>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Reiniciar Yomika-Voice"
                                      AutomationProperties.HelpText="Cierra y vuelve a abrir Yomika-Voice, con la versión instalada. Sirve si algo se traba.">
                <Button x:Name="BtnReiniciar" Content="Reiniciar" Padding="12,5" Background="#14FFFFFF"/>
              </HeaderedContentControl>
              <HeaderedContentControl Style="{StaticResource Fila}" Header="Restablecer todo"
                                      AutomationProperties.HelpText="Vuelve a los valores de config\settings.psd1">
                <Button x:Name="Restablecer" Content="Restablecer..." Padding="12,5" Background="#14FFFFFF"/>
              </HeaderedContentControl>

              <TextBlock Style="{StaticResource Seccion}" Text="Créditos"/>
              <!-- Las fuentes de terceros que se instalan, con su licencia: las del
                   diccionario salen del catalogo (config\idiomas.psd1). -->
              <HeaderedContentControl x:Name="CreditosFila" Style="{StaticResource Fila}" Header="Hecho con">
                <Button x:Name="BtnNotice" Content="Ver licencias" Padding="12,5" Background="#14FFFFFF"
                        ToolTip="Ver todas las licencias (NOTICE)"/>
              </HeaderedContentControl>
            </StackPanel>
          </StackPanel>
        </ScrollViewer>
      </DockPanel>
    </Grid>
  </Border>
</Window>
'@

$xamlAjustes = ConvertTo-DynamicXaml -Xaml (Add-AutomationNames (Convert-XamlLanguage $xamlAjustes))
$ajustesVentana = [Windows.Markup.XamlReader]::Load([Xml.XmlReader]::Create((New-Object IO.StringReader($xamlAjustes))))
Set-ThemeResources -Resources $ajustesVentana.Resources -Palette $script:paleta
# Todo lo que la ventana nombra (lo de dentro de las plantillas no sale aqui).
$aj = @{}
foreach ($m in [regex]::Matches($xamlAjustes, '\sx:Name="(\w+)"')) {
    $control = $ajustesVentana.FindName($m.Groups[1].Value)
    if ($null -ne $control) { $aj[$m.Groups[1].Value] = $control }
}
Enable-LiveRegion $aj.PerfilNota, $aj.AnticipadaNota, $aj.TradGlosarioEstado

$invariante = [Globalization.CultureInfo]::InvariantCulture
# Mientras el panel se llena con los valores actuales, los cambios de los
# controles no se guardan: solo los que hace el usuario.
$script:cargandoAjustes = $false

function Save-Ajuste {
    param([string]$Nombre, $Valor)

    $settings[$Nombre] = $Valor
    try {
        Save-UserSetting -Paths $paths -Name $Nombre -Value $Valor
    } catch {
        Write-DaemonLog "No pude guardar el ajuste ${Nombre}: $($_.Exception.Message)"
    }
}

$aj.TradGlosario.Add_TextChanged({
    if (!$script:cargandoAjustes) { $aj.TradGlosarioEstado.Text = T 'Cambios sin guardar' }
})
# La lista de antes de guardar, para el boton Deshacer.
$script:glosarioAnterior = $null
$aj.TradDeshacer.Add_Click({
    if ($null -eq $script:glosarioAnterior) { return }
    $aj.TradGlosario.Text = $script:glosarioAnterior -join [Environment]::NewLine
    $aj.TradGuardar.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
})
$aj.TradGuardar.Add_Click({
    $lines = @($aj.TradGlosario.Text -split '[\r\n]+' | Where-Object { $_.Trim() })
    try {
        $names = [string[]]@(Get-TranslationGlossary -Value $lines)
    } catch {
        $aj.TradGlosarioEstado.Text = T 'Usa hasta 32 líneas de 100 caracteres como máximo.'
        return
    }
    try {
        Save-UserSetting -Paths $paths -Name 'TranslateGlossary' -Value $names
        $script:glosarioAnterior = [string[]]@($settings.TranslateGlossary)
        $aj.TradDeshacer.IsEnabled = $true
        $settings.TranslateGlossary = $names
        $aj.TradGlosario.Text = $names -join [Environment]::NewLine
        $aj.TradGlosarioEstado.Text = T 'Glosario guardado'
    } catch {
        $aj.TradGlosarioEstado.Text = T 'No se pudo guardar el glosario.'
    }
})

function Save-VozIdioma {
    # La voz de Piper de un idioma (ADR 0018): en Voices, y en VoiceEs o
    # VoiceEn para es y en (Save-UserVoice), en el archivo y en memoria.
    param([string]$Lang, [string]$Nombre)

    try {
        Save-UserVoice -Paths $paths -Lang $Lang -Voice $Nombre -Settings $settings
    } catch {
        Set-SettingsVoice -Settings $settings -Lang $Lang -Voice $Nombre
        Write-DaemonLog "No pude guardar la voz de ${Lang}: $($_.Exception.Message)"
    }
}

# Varios cambios seguidos (o arrastrar el deslizador de la pausa) recargan los
# motores una sola vez, cuando pasa un momento sin nuevos cambios.
$script:aplicarVoz = New-Object Windows.Threading.DispatcherTimer
$script:aplicarVoz.Interval = [timespan]::FromMilliseconds(700)
$script:aplicarVoz.Add_Tick({
    $script:aplicarVoz.Stop()
    Update-SynthSettings
    Update-MotorNota
    Update-RendimientoNota
    Update-VozBasicaNota
    Update-PerfilNota
    Update-IdiomasVoces
})
function Request-SynthApply {
    $script:aplicarVoz.Stop()
    $script:aplicarVoz.Start()
}

function Restart-Lector {
    # El proceso nuevo espera a que este termine (-EsperarA), porque solo
    # puede haber uno. Al salir, los procesos de Piper y de Qwen ven cerrada
    # su entrada y terminan solos. Motivo: de donde se pidio (los ajustes, el
    # boton Reiniciar o la bandeja), para el registro. El icono de la bandeja
    # se quita antes: si no, queda uno muerto hasta pasar el raton encima.
    param([string]$Motivo = 'los ajustes')
    Save-PlayerState
    Write-DaemonLog ('Reinicio pedido desde {0}.' -f $Motivo)
    try { Write-PendingEventLog } catch { }
    try { if ($script:tray) { $script:tray.Visible = $false; $script:tray.Dispose() } } catch { }
    Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @(
        '-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass',
        '-File', ('"' + $paths.DaemonScript + '"'), '-EsperarA', $PID)
    [Environment]::Exit(0)
}

function Update-SkipLabels {
    $n = [int][double]$settings.SkipSeconds
    $ui.BtnBack.Content = "-$n"
    $ui.BtnFwd.Content = "+$n"
    $ui.BtnBack.ToolTip = "Retroceder $n segundos"
    $ui.BtnFwd.ToolTip = "Avanzar $n segundos"
}

function Update-MotorNota {
    # Que idiomas leen con Qwen3-TTS y por que alguno que lo pedia no.
    $voces = @(Get-QwenVoiceFolders -WorkDir ([string]$settings.QwenWorkDir) -RuntimeDir $paths.RuntimeDir)
    $conEntorno = Test-QwenRuntime -QwenVoice $qwenVoice
    $lineas = New-Object System.Collections.Generic.List[string]
    $conQwen = New-Object System.Collections.Generic.List[string]
    foreach ($lang in @(Get-IdiomasDeAjustes)) {
        $nombre = Get-LanguageName -Catalog $languageCatalog -Lang $lang
        $r = Limit-VoiceToProfile -Policy $script:perfil -Voice (Resolve-LanguageVoice -Settings $settings -Lang $lang -Voices $voces -Runtime $conEntorno -VramGB $vramGB -MinVramGB ([double]$settings.QwenMinVramGB))
        if ($r.Engine -eq 'qwen') { $conQwen.Add($nombre) }
        elseif ($r.Reason) {
            $porque = $(if ($conEntorno -and $vramGB -lt [double]$settings.QwenMinVramGB) {
                    (T 'la tarjeta gráfica tiene {0:N1} GB y esa voz pide {1}') -f $vramGB, [double]$settings.QwenMinVramGB
                } else { T 'no está la voz elegida' })
            $lineas.Add(((T '{0}: {1}, se lee con Piper.') -f $nombre, $porque))
        }
    }
    if ($conQwen.Count -gt 0) { $lineas.Insert(0, ((T 'Ahora con Qwen3-TTS: {0}. Piper lee lo demás y mientras otro paso ocupa la tarjeta gráfica.') -f ($conQwen -join ', '))) }
    elseif ($lineas.Count -eq 0 -and -not (Test-LeeKokoro 'es')) { $lineas.Add((T 'Ahora todos los idiomas leen con Piper.')) }
    if (Test-LeeKokoro 'es') { $lineas.Add((T 'Donde no lee Qwen3-TTS, Kokoro lee el español y el inglés, y Piper, lo demás (Modelos y equipo).')) }
    $aj.MotorNota.Text = ($lineas -join "`n")
}

function Test-LeeKokoro {
    # Si Kokoro lee ese idioma cuando no lo lee Qwen3-TTS.
    param([string]$Lang)
    return (Get-SynthAudioEngine -Config $synthConfig -Engine 'piper' -Lang $Lang) -eq 'kokoro'
}

function Update-VozBasicaNota {
    $medidas = Read-VoiceSpeeds -Path $paths.VoiceSpeedFile
    $medida = $(if ($medidas.ContainsKey('kokoro-es')) { (T 'Aquí Kokoro tarda {0:N2} veces lo que dura su audio.') -f [double]$medidas['kokoro-es'].factor } else { '' })
    Set-FilaAyuda $aj.VozBasicaFila $(if (-not (Test-KokoroInstalled -Dir $paths.KokoroDir)) {
            T 'Lee Piper. Kokoro suena más natural en español e inglés y va en la mayoría de equipos: está en Descargas y reparación.'
        } elseif (Test-LeeKokoro 'es') {
            ((T 'Kokoro lee el español y el inglés cuando no lee Qwen3-TTS; Piper, los demás idiomas y lo que falle.') + ' ' + $medida).Trim()
        } elseif ([string](Get-ProfileValue $script:perfil $settings 'BasicVoice') -eq 'auto') {
            ((T 'Lee Piper: en este equipo Kokoro no va con holgura, o falta medirla.') + ' ' + $medida).Trim()
        } else { T 'Lee Piper.' })
}

function Update-RendimientoNota {
    $ahorroElegido = ([string](Get-ProfileValue $script:perfil $settings 'Performance')) -eq 'ahorro'
    $aj.MinutosFila.Visibility = $(if ($ahorroElegido) { 'Visible' } else { 'Collapsed' })
    Set-FilaAyuda $aj.RendimientoFila $(if (-not ((Test-QwenRuntime -QwenVoice $qwenVoice) -and $vramGB -ge [double]$settings.QwenMinVramGB)) {
            T 'Solo cambia algo con las voces de Qwen3-TTS: Piper apenas usa recursos.'
        } elseif ($ahorroElegido) {
            T 'La voz de Qwen3-TTS se carga al leer (la primera lectura espera unos 20 s) y se libera tras el tiempo de abajo sin leer. Sin lecturas no ocupa la tarjeta ni la memoria.'
        } else {
            T 'La voz de Qwen3-TTS queda cargada: cada lectura empieza en 1 o 2 s. Ocupa unos 5 GB de la tarjeta y 2,3 GB de RAM, y los cede si otro programa los necesita.'
        })
}

function Get-PerfilTexto {
    # Con que se leeria y se traduciria ahora mismo, y por que. La traduccion la
    # decide su hilo (TranslateStatus.Preview) con la memoria que hay.
    $lineas = New-Object System.Collections.Generic.List[string]
    $basica = $(if (Test-LeeKokoro (Get-UiLanguage)) { 'Kokoro' } else { 'Piper' })
    $conPropia = @($engines.Values) -contains 'qwen'
    $entorno = Test-QwenRuntime -QwenVoice $qwenVoice
    if ($conPropia) { $lineas.Add((T 'Lectura: tu voz de Qwen3-TTS, en la tarjeta gráfica.')) }
    else {
        $porque = $(if (-not $script:perfil.GpuAllowed) { T 'este perfil no usa la tarjeta gráfica' }
            elseif (-not $entorno) { T 'no hay una voz propia instalada' }
            elseif ($vramGB -le 0) { T 'no hay una tarjeta NVIDIA' }
            elseif ($vramGB -lt [double]$settings.QwenMinVramGB) { (T 'la tarjeta gráfica tiene {0:N1} GB y esa voz pide {1}') -f $vramGB, [double]$settings.QwenMinVramGB }
            else { T 'es la voz elegida en Idiomas y voces' })
        $lineas.Add(((T 'Lectura: {0}, en el procesador; {1}.') -f $basica, $porque))
    }
    $p = $(if ($null -ne $sync.TranslateStatus) { $sync.TranslateStatus.Preview })
    if ([bool]$settings.Translate -and $null -ne $p -and $p.Id) {
        $nombre = { param($id) if ($id -eq 'bergamot') { 'Bergamot' } elseif ($nombresModelo.ContainsKey($id)) { $nombresModelo[$id] } else { $id } }
        $linea = $(if ($p.Where -eq 'gpu') { T 'Traducción: {0}, en la tarjeta gráfica.' } else { T 'Traducción: {0}, en el procesador.' }) -f (& $nombre $p.Id)
        if ($conPropia -and $p.Voice -eq 'piper' -and $p.Where -eq 'gpu') { $linea += ' ' + ((T 'Mientras tanto se lee con {0}: tu voz le deja la tarjeta.') -f $basica) }
        if ($null -ne $p.Blocked) {
            $quien = & $nombre $p.Blocked.Id
            $linea += ' ' + $(switch ($p.Blocked.Kind) {
                    'busy' { (T '{0} espera: otro paso está usando la tarjeta gráfica.') -f $quien }
                    'nogpu' { (T '{0} necesita una tarjeta NVIDIA.') -f $quien }
                    default { (T '{0} no cabe ahora: necesita {1:N1} GB y hay {2:N1}.') -f $quien, ($p.Blocked.NeedMiB / 1024), ([Math]::Max(0, $p.Blocked.HaveMiB) / 1024) }
                })
        }
        $lineas.Add($linea)
    }
    switch ($script:perfil.Id) {
        'auto' { if ($script:perfil.Limited) { $lineas.Add((T 'Este equipo tiene poca memoria o pocos núcleos: se usa lo más ligero, salvo lo que elijas tú.')) } }
        'limited' { $lineas.Add((T 'El traductor cede el paso a tus otros programas.')) }
        'balanced' { $lineas.Add((T 'Un solo modelo pesado a la vez en la tarjeta gráfica: tu voz no se cierra para traducir.')) }
        'maximum' { $lineas.Add((T 'Lo mejor que haya instalado, aunque tarde más en empezar y ocupe más memoria.')) }
    }
    if ($script:perfil.Id -ne 'auto') { $lineas.Add((T 'Este perfil decide los ajustes que se ven apagados; los tuyos vuelven con Automático.')) }
    return ($lineas -join "`n")
}

function Get-AnticipadaTexto {
    # Que se prepara por delante ahora y por que. Sin una lectura en curso se
    # decide como si empezara una corta.
    if ($null -eq $state.Ahead.Policy -or $state.Chunks.Count -eq 0) { Update-ReadAheadPolicy }
    $p = $state.Ahead.Policy
    $que = switch ($p.Effective) {
        'full' { T 'Se prepara el texto entero, también en pausa: puedes saltar a cualquier parte.' }
        'balanced' { T 'Se preparan unos 15 minutos por delante.' }
        'limited' { T 'Se preparan unos 3 minutos por delante.' }
        default { T 'Se preparan unos 30 segundos por delante: gasta lo mínimo, y un salto hacia delante casi siempre espera.' }
    }
    $porque = switch ($p.Why) {
        'profile' { T 'Es lo que corresponde a un equipo limitado.' }
        'battery' { T 'El equipo funciona con batería; enchufado se prepara entero.' }
        'size' { T 'El texto es muy largo y entero ocuparía más de 2 GB.' }
        'disk' { T 'Queda poco espacio en el disco, y se deja 1 GB libre.' }
        default { '' }
    }
    return ("$que $porque").Trim()
}

function Update-PerfilNota {
    $aj.PerfilNota.Text = Get-PerfilTexto
    $aj.AnticipadaNota.Text = Get-AnticipadaTexto
    foreach ($par in @(@('BasicVoice', 'VozBasicaFila'), @('Performance', 'RendimientoFila'), @('TranslateQuality', 'TradCalidadFila'), @('TranslatePriority', 'TradPrioridadFila'), @('TranslateDevice', 'TradDondeFila'))) {
        $aj[$par[1]].IsEnabled = $script:perfil.Id -eq 'auto' -or -not $script:perfil.Overrides.ContainsKey($par[0])
    }
}

# Al cambiar algo que afecta a la traduccion, su hilo vuelve a decidir en un
# momento: la nota lo espera hasta 10 s.
$script:perfilTimer = New-Object Windows.Threading.DispatcherTimer
$script:perfilTimer.Interval = [timespan]::FromMilliseconds(500)
$script:perfilTimer.Add_Tick({
    $script:perfilVueltas--
    Update-PerfilNota
    if ($script:perfilVueltas -le 0) { $script:perfilTimer.Stop() }
})
function Request-ProfileApply {
    param([switch]$Voice)
    Update-ProfilePolicy
    Update-ProfileOptions
    Reset-ReadAhead -Apply
    [void]$sync.TranslateSignal.Set()
    if ($Voice) { Request-SynthApply }
    Update-PerfilNota
    $script:perfilVueltas = 20
    $script:perfilTimer.Start()
}

function Confirm-MaximumProfile {
    # Maximo dice antes cuanto puede ocupar y que se cierra, y pide un si.
    param([string]$Valor)
    if ($Valor -ne 'maximum') { return $true }
    $p = $(if ($null -ne $sync.TranslateStatus) { $sync.TranslateStatus.Preview })
    $partes = New-Object System.Collections.Generic.List[string]
    $partes.Add((T 'Máximo usa lo mejor que haya instalado, aunque el equipo vaya más lento mientras tanto.'))
    if ($null -ne $p -and $null -ne $p.Cost) {
        if ($p.Cost.GpuMiB -gt 0) { $partes.Add(((T 'Tarjeta gráfica: hasta {0:N1} GB (ahora hay {1:N1} libres).') -f ($p.Cost.GpuMiB / 1024), ([Math]::Max(0, $p.GpuFreeMiB) / 1024))) }
        if ($p.Cost.RamMiB -gt 0) { $partes.Add(((T 'Memoria RAM: hasta {0:N1} GB (ahora hay {1:N1} disponibles).') -f ($p.Cost.RamMiB / 1024), ($p.RamAvailableMiB / 1024))) }
        if ($p.Cost.Suspends) { $partes.Add((T 'Tu voz puede cerrarse mientras traduce el modelo grande, y vuelve después.')) }
    } else { $partes.Add((T 'Todavía no se sabe cuánta memoria ocuparía.')) }
    $partes.Add((T 'No cierra ninguno de tus programas y deja libre el margen de siempre: lo que no quepa no se carga.'))
    $partes.Add((T '¿Usar el perfil Máximo?'))
    return (Show-MaximumQuestion ($partes -join "`n`n")) -eq 'Yes'
}

function Show-MaximumQuestion {
    param([string]$Texto)
    return Invoke-SettingsDialog { [Windows.MessageBox]::Show($ajustesVentana, $Texto, 'Yomika-Voice', 'YesNo', 'Question', 'No') }
}

function Update-MuestraNota {
    param([string]$Estado, [string]$Motor = '', [bool]$Suplente = $false)
    $activa = $Estado -in 'generando', 'suena'
    $aj.BtnMuestra.Content = $(if ($activa) { T 'Parar' } else { T 'Escuchar' })
    $nombre = $(switch ($Motor) { 'qwen' { T 'tu voz de Qwen3-TTS' } 'kokoro' { 'Kokoro' } default { 'Piper' } })
    Set-FilaAyuda $aj.MuestraFila $(switch ($Estado) {
            'generando' { T 'Preparando la muestra...' }
            'suena' { ((T 'Suena {0}.') -f $nombre) + $(if ($Suplente) { ' ' + (T 'Tu voz no está cargada ahora, y la muestra no la carga.') } else { '' }) }
            'fallo' { T 'No se pudo generar la muestra.' }
            default { T 'Una frase con la voz que leería ahora. Si hay una lectura, se pausa y sigue después.' }
        })
}

function Update-TraduccionPanel {
    # Solo se ve lo que el equipo puede usar: sin traductor instalado, un aviso
    # que lleva a las descargas; la calidad, con los dos traductores; la
    # prioridad de la tarjeta, si la voz propia y el mejor traductor no caben
    # juntos (lo dice el hilo de traduccion); el modelo, con mas de uno; donde
    # corre, con alguno. Con la traduccion apagada, tampoco lo suyo.
    $s = $sync.TranslateStatus
    $instalados = [string[]]@()
    if ($null -ne $s -and $null -ne $s.Installed) { $instalados = [string[]]$s.Installed }
    if ($instalados.Count -eq 0) {
        $instalados = [string[]]@(Get-InstalledTranslators -TranslateDir $paths.TranslateDir | ForEach-Object { [string]$_.Id })
    }
    $hayBasico = $instalados -contains 'bergamot'
    $modelos = @($instalados | Where-Object { $_ -ne 'bergamot' })
    $hay = $instalados.Count -gt 0
    $activa = $hay -and [bool]$settings.Translate

    $atajo = [string](Get-ConfiguredHotkeys -Settings $settings).translate
    $aj.TraduccionNota.Text = $(if (-not $hay) { T 'No hay ningún traductor instalado: se baja en «Descargas y reparación».' }
        elseif ($atajo) { (T 'Selecciona un texto en inglés o en español y pulsa {0}: se traduce al otro idioma y se lee. Funciona sin conexión.') -f $atajo }
        else { T 'El atajo de traducir está desactivado: ponle uno en Atajos de teclado.' })
    $aj.BtnTradDescargas.Visibility = Get-Visibilidad (-not $hay)

    $aj.TraducirFila.Visibility = Get-Visibilidad $hay
    $aj.TradBasica.Visibility = Get-Visibilidad $hayBasico
    $aj.TradAlta.Visibility = Get-Visibilidad ($modelos.Count -gt 0)
    $aj.TradCalidadFila.Visibility = Get-Visibilidad ($activa -and $hayBasico -and $modelos.Count -gt 0)
    # La calidad Alta se ofrece donde el equipo puede con ella.
    $puedeAlta = $activa -and $modelos.Count -eq 0 -and $null -ne $script:limitesEquipo -and -not (Get-ImpedimentoDePieza 'high')
    if ($puedeAlta) {
        $aj.BtnAgregarAlta.Content = (T 'Descargar · {0}') -f (Format-ComponentSize (Get-EstadoDePieza 'high').Missing)
        $aj.BtnAgregarAlta.IsEnabled = $null -eq $script:idiomaEnMarcha
    }
    $aj.AgregarAltaFila.Visibility = Get-Visibilidad $puedeAlta
    $aj.TradRevisionFila.Visibility = Get-Visibilidad $activa
    $aj.TradAvisoFila.Visibility = Get-Visibilidad $activa
    $aj.TradGlosarioFila.Visibility = Get-Visibilidad $activa
    $aj.TradSubtitulosFila.Visibility = Get-Visibilidad $activa
    $aj.TradMarcaFila.Visibility = Get-Visibilidad $activa
    $prioridad = $activa -and $null -ne $s -and [bool]$s.PriorityNeeded
    foreach ($n in 'TradPrioridadFila', 'TradVueltaFila', 'TradMinutosFila') { $aj[$n].Visibility = Get-Visibilidad $prioridad }
    # Los minutos solo se cambian con la vuelta activada.
    $aj.TradMinutosFila.IsEnabled = [bool]$settings.TranslateAutoReturn
    foreach ($opcion in $script:controlesAjuste.TradModelo.Items) {
        if ([string]$opcion.Tag -ne '') { $opcion.Visibility = Get-Visibilidad ($instalados -contains [string]$opcion.Tag) }
    }
    $aj.TradModeloFila.Visibility = Get-Visibilidad ($activa -and $modelos.Count -gt 1)
    $aj.TradDondeFila.Visibility = Get-Visibilidad ($activa -and $modelos.Count -gt 0)
    $aj.TradDondeGpu.Visibility = Get-Visibilidad ($vramGB -gt 0)
    Update-MedirNota
    Update-Secciones
}

$script:midiendo = $false
$script:medirError = ''

function Update-MedirNota {
    # El estado de "Medir este equipo": midiendo, el error, o cuando se midio.
    param($Evento = $null)

    if ($null -ne $Evento) {
        switch ([string]$Evento.State) {
            'start' { $script:midiendo = $true }
            'done'  { $script:midiendo = $false }
            'error' { $script:midiendo = $false; $script:medirError = [string]$Evento.Error }
        }
        # Las voces se miden primero: al terminar (bien o mal), el aviso.
        if ([string]$Evento.State -ne 'start') { try { Update-SynthSettings; Update-VozAviso } catch { } }
    }
    $aj.BtnMedir.IsEnabled = -not $script:midiendo
    if ($script:midiendo) {
        Set-FilaAyuda $aj.MedirFila (T 'Midiendo... puede tardar unos minutos.')
        return
    }
    if ($script:medirError) {
        Set-FilaAyuda $aj.MedirFila ((T 'No se pudo medir: {0}') -f $script:medirError)
        $script:medirError = ''
        return
    }
    $archivo = Join-Path $paths.RuntimeDir 'perfil_equipo.json'
    $perfil = $null
    if ([IO.File]::Exists($archivo)) {
        try { $perfil = [IO.File]::ReadAllText($archivo) | ConvertFrom-Json } catch { $perfil = $null }
    }
    Set-FilaAyuda $aj.MedirFila $(if ($null -ne $perfil -and $perfil.fecha) {
            (T 'Medido el {0}: {1} combinaciones.') -f $perfil.fecha, @($perfil.combinaciones.PSObject.Properties).Count
        } else { T 'Sin medir: se usan las cifras de un equipo de referencia.' })
}

function Get-VocesPiper {
    # La voz de Piper elegida para cada idioma, si esta instalada: idioma ->
    # modelo.
    $voces = @{}
    foreach ($lang in @('es', 'en')) {
        $v = Get-VoiceModelPath -Paths $paths -Settings $settings -Lang $lang
        if ($v.Ready) { $voces[$lang] = $v.Model }
    }
    return $voces
}

function Start-DeviceMeasure {
    # El boton de los ajustes y la orden "measure" de la tuberia. Lleva las
    # voces de Piper elegidas, que se miden primero.
    if ($script:midiendo) { return }
    $script:midiendo = $true
    $sintesis = @{ LengthScale = $settings.LengthScale; SentenceSilence = $settings.SentenceSilence; NoiseScale = $settings.NoiseScale; NoiseW = $settings.NoiseW }
    $sync.TranslateJobs.Enqueue(@{ Kind = 'measure'; Id = 0; Voices = (Get-VocesPiper); Synth = $sintesis })
    [void]$sync.TranslateSignal.Set()
    Write-DaemonLog 'Medir este equipo: pedido.'
    Update-MedirNota
}

function Update-PlayerLayout {
    # La barra primero: con otra escala cambia el ancho que cabe.
    Update-BarLayout
    if ($window.IsVisible) {
        $window.UpdateLayout()
        Set-PlayerPosition
    }
}

function Set-PanelSize {
    param([double]$Alto = 0, [double]$Ancho = 0)
    if ($Alto -gt 0) { $ui.TextPanel.Height = $Alto; $script:panelAlto = $Alto }
    # El ancho es el de todo el reproductor; la barra se reparte en el.
    if ($Ancho -gt 0) { $script:panelAncho = $Ancho }
    Update-PlayerLayout
    Save-PlayerState
}

# --------------------------------------------------------------------------
# Cada grupo es un ajuste: el Tag de su lista o de su interruptor es el nombre
# del grupo, y el de cada opcion de la lista, su valor.
# --------------------------------------------------------------------------
$gruposAjustes = @{
    IdiomaUI    = @{ Clave = 'Language'; Aplicar = { param($v) Restart-Lector } }
    VozBasica   = @{ Clave = 'BasicVoice'; Aplicar = { param($v) Request-SynthApply } }
    Principal   = @{ Clave = 'MainLanguage'; Aplicar = { param($v) Request-SynthApply } }
    Segundo     = @{ Clave = 'SecondLanguage'; Aplicar = { param($v) Request-SynthApply } }
    Tema        = @{ Clave = 'Theme'; Aplicar = { param($v) Set-AppTheme } }
    Acento      = @{ Clave = 'Accent'; Aplicar = { param($v) Set-AppTheme } }
    Escala      = @{ Clave = 'PlayerScale'; Tipo = 'double'; Aplicar = { param($v) Set-PlayerScale $v; Update-PlayerLayout } }
    Panel       = @{ Clave = 'PanelOnShow' }
    # La palabra que se lee (1.5.1): el reproductor lee el ajuste en cada
    # pulso, asi que se aplica al momento.
    Tablas      = @{ Clave = 'ReadTables'; Tipo = 'bool' }
    Palabra     = @{ Clave = 'HighlightWord'; Tipo = 'bool'; Aplicar = { param($v) if (-not $v) { Clear-WordHighlight } } }
    Perfil      = @{ Clave = 'DeviceProfile'; Confirmar = { param($v) Confirm-MaximumProfile $v }; Aplicar = { param($v) Request-ProfileApply -Voice; Update-RendimientoNota } }
    Anticipada  = @{ Clave = 'ReadAhead'; Aplicar = { param($v) Reset-ReadAhead -Apply; Update-PerfilNota } }
    Rendimiento = @{ Clave = 'Performance'; Aplicar = { param($v) Update-RendimientoNota; Request-SynthApply } }
    AvisoUpdate = @{ Clave = 'UpdateCheck'; Tipo = 'bool' }
    # Actualizar solo (1.5.4): con No aparece el aviso de antes.
    ActualizarSolo = @{ Clave = 'UpdateAuto'; Tipo = 'bool'; Aplicar = { param($v) Update-ActualizarFila } }
    EsperaQwen  = @{ Clave = 'QwenLoadWaitSeconds'; Tipo = 'double'; Aplicar = { param($v) $synthConfig.Qwen.WaitSeconds = [double]$v } }
    Minutos     = @{ Clave = 'SaverIdleMinutes'; Tipo = 'double'; Aplicar = { param($v) Request-SynthApply } }
    Cerrar      = @{ Clave = 'PlayerAutoClose'; Tipo = 'bool'; Aplicar = { param($v) Update-PinButton } }
    CerrarTrad  = @{ Clave = 'PlayerAutoCloseTranslation'; Tipo = 'bool'; Aplicar = { param($v) Update-PinButton } }
    Salto       = @{ Clave = 'SkipSeconds'; Tipo = 'double'; Aplicar = { param($v) Update-SkipLabels } }
    Idioma      = @{ Clave = 'FallbackLanguage' }
    # Traduccion (ADR 0016): el hilo de traduccion lee $translateConfig en cada
    # traduccion y en cada revision, asi que se aplica al momento.
    Traducir      = @{ Clave = 'Translate'; Tipo = 'bool'; Aplicar = { param($v) $translateConfig.Enabled = [bool]$v; Update-TraduccionPanel; Update-TranslateButtons } }
    TradCalidad   = @{ Clave = 'TranslateQuality'; Aplicar = { param($v) Request-ProfileApply } }
    TradPrioridad = @{ Clave = 'TranslatePriority'; Aplicar = { param($v) Request-ProfileApply } }
    TradVuelta    = @{ Clave = 'TranslateAutoReturn'; Tipo = 'bool'; Aplicar = { param($v) $translateConfig.AutoReturn = [bool]$v; Update-TraduccionPanel } }
    TradMinutos   = @{ Clave = 'TranslateReturnMinutes'; Tipo = 'double'; Aplicar = { param($v) $translateConfig.ReturnMinutes = [double]$v } }
    # El modo subtitulos guarda tambien el ajuste viejo (modo practica), con
    # el mismo valor, para que una version anterior lo lea igual.
    TradRevision  = @{ Clave = 'TranslateReview' }
    TradAviso     = @{ Clave = 'TranslateReviewSound'; Tipo = 'bool' }
    TradPractica  = @{ Clave = 'TranslateSubtitles'; Tipo = 'bool'; Tambien = 'TranslatePractice' }
    # La marca del texto pequeno de una traduccion (1.5.3): se vuelve a pintar
    # al momento.
    TradMarca     = @{ Clave = 'TranslateMarkOther'; Aplicar = { param($v)
            if ($null -ne $state.Translation -and $null -ne $state.Translation.Pairs) { foreach ($p in $state.Translation.Pairs) { $p.Mark = $null } }
            Update-Highlight -Force } }
    DicPanel      = @{ Clave = 'DictionaryPanel'; Tipo = 'bool'; Aplicar = { param($v) $translateConfig.DictEnabled = [bool]$v } }
    DicMostrar    = @{ Clave = 'DictionaryShow' }
    DicPropio     = @{ Clave = 'DictionaryOwnLanguage'; Tipo = 'bool'; Aplicar = { param($v) $translateConfig.DictOwn = [bool]$v } }
    TradModelo    = @{ Clave = 'TranslateModel'; Aplicar = { param($v) $translateConfig.Model = [string]$v } }
    TradDonde     = @{ Clave = 'TranslateDevice'; Aplicar = { param($v) Request-ProfileApply } }
    DicIdioma   = @{ Clave = ''; Defecto = 'es'; Aplicar = { param($v) $script:dicIdioma = $v; Update-DicLista } }
    DicMotor    = @{ Clave = ''; Defecto = 'piper'; Aplicar = { param($v) $script:dicMotor = $v; Update-DicLista } }
}

function Update-DiccionarioAjuste {
    # Lo del diccionario del panel, solo si esta instalado; si no, el aviso que
    # lleva a las descargas.
    $hay = [bool]$script:dictAvailable
    $aj.DicFaltaBloque.Visibility = Get-Visibilidad (-not $hay)
    foreach ($n in 'DicPanelFila', 'DicMostrarFila', 'AnkiFila', 'AnkiNotaBloque') { $aj[$n].Visibility = Get-Visibilidad $hay }
    # Quien instalo el diccionario antes de la 1.8.0 no tiene las definiciones
    # en espanol hasta completarlo en Descargas.
    $aj.DicPropioFila.Visibility = Get-Visibilidad ($hay -and $script:dictHayPropias)
    Update-Secciones
}

function Sync-OpcionesAjuste {
    # Pone en el panel de ajustes el valor actual de un grupo, cuando el ajuste
    # cambio desde otro sitio (los botones del reproductor).
    param([string]$Grupo)

    $g = $gruposAjustes[$Grupo]
    if ($null -eq $g -or -not $g.Clave) { return }
    $antes = $script:cargandoAjustes
    $script:cargandoAjustes = $true
    try { Set-ControlAjuste -Grupo $Grupo -Valor $settings[$g.Clave] } finally { $script:cargandoAjustes = $antes }
}

function ConvertTo-ValorAjuste {
    param([string]$Texto, [string]$Tipo)
    if ($Tipo -eq 'double') { return [double]::Parse($Texto, $invariante) }
    return $Texto
}

function Test-MismoValor {
    param($Actual, $Valor)
    if (($Actual -is [ValueType]) -and ($Valor -is [double])) {
        return [Math]::Abs([double]$Actual - $Valor) -lt 0.001
    }
    return ([string]$Actual) -ieq ([string]$Valor)
}

function Get-NodosAjuste {
    # Los elementos del arbol logico de un nodo, tambien los que no se ven.
    param($Nodo)
    foreach ($hijo in [Windows.LogicalTreeHelper]::GetChildren($Nodo)) {
        if ($hijo -is [Windows.FrameworkElement]) {
            $hijo
            if ($hijo -isnot [Windows.Controls.ComboBox] -and $hijo -isnot [Windows.Controls.TextBlock]) { Get-NodosAjuste $hijo }
        }
    }
}

$script:listaAbierta = $false
function Add-ListaEventos {
    # Una lista abierta puede salirse de la ventana: mientras, un clic fuera no
    # la esconde. Y la rueda sobre una lista cerrada mueve la pagina: si no,
    # cambiaba el ajuste al pasar por encima.
    param($Lista)
    $Lista.Add_DropDownOpened({ $script:listaAbierta = $true })
    $Lista.Add_DropDownClosed({ $script:listaAbierta = $false })
    $Lista.Add_PreviewMouseWheel({
        param($x, $e)
        if ($x.IsDropDownOpen) { return }
        $aj.Scroll.ScrollToVerticalOffset($aj.Scroll.VerticalOffset - $e.Delta)
        $e.Handled = $true
    })
}

# Grupo -> la lista o el interruptor que lo cambia (su Tag es el grupo).
$script:controlesAjuste = @{}
foreach ($nodo in @(Get-NodosAjuste $aj.Paginas)) {
    if (($nodo -is [Windows.Controls.ComboBox] -or $nodo -is [Windows.Controls.CheckBox]) -and $nodo.Tag -is [string] -and $gruposAjustes.ContainsKey($nodo.Tag)) {
        $script:controlesAjuste[$nodo.Tag] = $nodo
    }
    if ($nodo -is [Windows.Controls.ComboBox]) { Add-ListaEventos $nodo }
    # El control de una fila se llama como ella: el XAML no lo repite.
    if ($nodo -is [Windows.Controls.HeaderedContentControl] -and $nodo.Content -is [Windows.Controls.Control]) {
        $control = $nodo.Content
        if ($control -isnot [Windows.Controls.Button] -or $control.Style -eq $ajustesVentana.FindResource('Abre')) {
            if (-not [Windows.Automation.AutomationProperties]::GetName($control)) { [Windows.Automation.AutomationProperties]::SetName($control, [string]$nodo.Header) }
        }
        [Windows.Automation.AutomationProperties]::SetHelpText($control, [Windows.Automation.AutomationProperties]::GetHelpText($nodo))
    }
}

function Get-Visibilidad {
    param([bool]$Ver)
    if ($Ver) { return 'Visible' }
    return 'Collapsed'
}

function Set-FilaAyuda {
    # La explicacion de una fila, que tambien lee el lector de pantalla al
    # llegar a su control.
    param($Fila, [string]$Texto)
    [Windows.Automation.AutomationProperties]::SetHelpText($Fila, $Texto)
    if ($Fila.Content -is [Windows.Controls.Control]) { [Windows.Automation.AutomationProperties]::SetHelpText($Fila.Content, $Texto) }
}

function Set-ControlAjuste {
    # Pone un valor en el control de su grupo. Un valor que no esta entre las
    # opciones (escrito a mano en el archivo) deja la lista sin elegir.
    param([string]$Grupo, $Valor)

    $control = $script:controlesAjuste[$Grupo]
    if ($control -is [Windows.Controls.CheckBox]) { $control.IsChecked = [bool]$Valor; return }
    $elegida = $null
    foreach ($opcion in $control.Items) {
        if (Test-MismoValor $Valor (ConvertTo-ValorAjuste ([string]$opcion.Tag) $gruposAjustes[$Grupo].Tipo)) { $elegida = $opcion; break }
    }
    $control.SelectedItem = $elegida
}

# Las voces de Piper que hay en voices\: "es_MX-claude-high" se muestra como
# "claude · MX · alta".
$calidades = @{ x_low = (T 'muy baja'); low = (T 'baja'); medium = (T 'media'); high = (T 'alta') }
$idiomasActivos = @(@($settings.Languages) | ForEach-Object { ([string]$_).ToLowerInvariant() })

function Get-VozEtiqueta {
    # Como se muestra una voz: "claude · MX · alta"; un nombre que no tiene esa
    # forma, tal cual. La usan las listas de voces y el aviso de la voz lenta.
    param([string]$Nombre)
    if ($Nombre -match '^[a-z]{2}_([A-Z]{2})-(.+)-(x_low|low|medium|high)$') {
        return '{0} · {1} · {2}' -f $Matches[2], $Matches[1], $calidades[$Matches[3]]
    }
    return $Nombre
}

function Get-IdiomasDeAjustes {
    # Los idiomas instalados en el orden del catalogo; el espanol, siempre.
    return @(@($languageCatalog.Codigos) | Where-Object { $_ -eq 'es' -or $idiomasActivos -contains $_ })
}

function Get-VozDeFabrica {
    # El nombre con que se muestra una voz si la persona no le puso otro.
    param([hashtable]$Voz)
    if ($Voz.Kind -eq 'alta') {
        $base = $(if ($Voz.DefaultName) { $Voz.DefaultName } else { $Voz.Id })
        return (T '{0} · sin entrenar') -f $base
    }
    if ($Voz.DefaultName) { return $Voz.DefaultName }
    if ($Voz.Id -eq 'voz_app') { return (T 'Mi voz') }
    return $Voz.Id
}

function Save-MotorIdioma {
    # El motor de un idioma: EngineEs, EngineEn o, para los demas, Engines.
    param([string]$Lang, [string]$Motor)
    if ($Lang -eq 'es') { Save-Ajuste 'EngineEs' $Motor; return }
    if ($Lang -eq 'en') { Save-Ajuste 'EngineEn' $Motor; return }
    $motores = ConvertTo-PlainHashtable -Value $settings.Engines
    $motores[$Lang] = $Motor
    Save-Ajuste 'Engines' $motores
}

$script:alElegirVoz = {
    param($sender, $e)
    if ($script:cargandoAjustes) { return }
    if ($null -eq $sender.SelectedItem) { return }
    $lang = [string]$sender.SelectedItem.Tag.Lang
    $key = [string]$sender.SelectedItem.Tag.Key
    $motor = $key.Substring(0, $key.IndexOf(':'))
    $id = $key.Substring($motor.Length + 1)
    if ($motor -eq 'piper') {
        Save-VozIdioma $lang $id
    } else {
        $elegidas = ConvertTo-PlainHashtable -Value $settings.QwenVoices
        $elegidas[$lang] = $id
        Save-Ajuste 'QwenVoices' $elegidas
    }
    Save-MotorIdioma -Lang $lang -Motor $motor
    Write-DaemonLog ('Voz de {0}: {1}.' -f $lang, $key)
    Request-SynthApply
    Update-VozAviso
    # La pagina se rehace con la voz nueva, cuando la lista termine de cerrarse.
    [void]$ajustesVentana.Dispatcher.BeginInvoke([Action]{ Update-IdiomasVoces }, [Windows.Threading.DispatcherPriority]::Background)
}

function New-AjusteTexto {
    param([string]$Texto, [string]$Estilo = 'Nota')
    $b = New-Object Windows.Controls.TextBlock
    $b.Style = $ajustesVentana.FindResource($Estilo)
    $b.Text = $Texto
    $b.TextWrapping = 'Wrap'
    return $b
}

function New-AjusteFila {
    # Una fila hecha en codigo, igual que las del XAML. Claves: otras palabras
    # con las que el buscador tambien la encuentra.
    param([string]$Nombre, [string]$Ayuda = '', $Control = $null, [string]$Claves = '')

    $fila = New-Object Windows.Controls.HeaderedContentControl
    $fila.Style = $ajustesVentana.FindResource('Fila')
    $fila.Header = $Nombre
    $fila.Uid = $Claves
    if ($null -ne $Control) {
        $fila.Content = $Control
        if ($Control -is [Windows.Controls.Button] -and $Control.Style -eq $ajustesVentana.FindResource('Abre')) { $fila.Style = $ajustesVentana.FindResource('FilaAbre') }
        if ($Control -is [Windows.Controls.Control] -and -not [Windows.Automation.AutomationProperties]::GetName($Control)) {
            [Windows.Automation.AutomationProperties]::SetName($Control, $(if ($Control -is [Windows.Controls.Button] -and $Control.Style -ne $ajustesVentana.FindResource('Abre')) { '{0}: {1}' -f $Nombre, $Control.Content } else { $Nombre }))
        }
    }
    Set-FilaAyuda $fila $Ayuda
    return $fila
}



function New-AjusteBoton {
    # Con Estilo "Abre", la flecha que lleva a otra pagina.
    param([string]$Texto, $Etiqueta, [scriptblock]$AlPulsar, [string]$Estilo = '')
    $b = New-Object Windows.Controls.Button
    if ($Estilo) { $b.Style = $ajustesVentana.FindResource($Estilo) }
    else {
        $b.Content = $Texto
        $b.Padding = New-Object Windows.Thickness(12, 5, 12, 5)
        $b.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'T_14FFFFFF')
    }
    $b.Tag = $Etiqueta
    $b.Add_Click($AlPulsar)
    return $b
}

function New-VozOpcion {
    param([string]$Lang, [string]$Key, [string]$Fabrica, [string]$Grupo, [bool]$Disponible = $true, [string]$Aviso = '')
    $opcion = New-Object Windows.Controls.ComboBoxItem
    $opcion.Tag = @{ Lang = $Lang; Key = $Key; Fabrica = $Fabrica }
    $opcion.Content = '{0} ({1})' -f (Get-VoiceName -Settings $settings -Key $Key -Default $Fabrica), $Grupo
    $opcion.ToolTip = $(if ($Aviso) { $Aviso } else { $Key.Substring($Key.IndexOf(':') + 1) })
    $opcion.IsEnabled = $Disponible
    return $opcion
}

function Get-VocesDeIdioma {
    # Lo que se puede elegir en un idioma y lo que esta elegido: lo usan su
    # fila y su pagina.
    param([string]$Lang)

    $voces = @(Get-QwenVoiceFolders -WorkDir ([string]$settings.QwenWorkDir) -RuntimeDir $paths.RuntimeDir)
    $conEntorno = Test-QwenRuntime -QwenVoice $qwenVoice
    $conTarjeta = $vramGB -ge [double]$settings.QwenMinVramGB
    $aviso = $(if (-not $conEntorno) { T 'Falta Qwen3-TTS: ver Crea tu propia voz.' } elseif (-not $conTarjeta) { T 'La tarjeta gráfica de este equipo no alcanza.' } else { '' })
    $puede = $conEntorno -and $conTarjeta
    $soloAlta = Test-LanguageHighOnly -Catalog $languageCatalog -Lang $Lang

    $opciones = New-Object System.Collections.Generic.List[object]
    if (-not $soloAlta) {
        $instaladas = @(Get-ChildItem -LiteralPath $paths.VoicesDir -Filter '*.onnx' -ErrorAction SilentlyContinue | Sort-Object Name |
            Where-Object { Test-Path -LiteralPath ($_.FullName + '.json') } | ForEach-Object { $_.BaseName })
        $agregadas = @(Get-ChildItem -LiteralPath $paths.VoicesDir -Filter '*.agregada' -ErrorAction SilentlyContinue | ForEach-Object { $_.BaseName })
        $visibles = @(Select-VisibleVoice -Names $instaladas -Added $agregadas -Configured (@($settings.VoiceEs, $settings.VoiceEn) + @($(if ($settings.Voices) { $settings.Voices.Values }))))
        foreach ($v in @($visibles | Where-Object { $_ -like "$($Lang)_*" })) {
            $opciones.Add((New-VozOpcion -Lang $Lang -Key "piper:$v" -Fabrica (Get-VozEtiqueta -Nombre $v) -Grupo (T 'básica')))
        }
    }
    $altas = @($voces | Where-Object { $_.Kind -eq 'alta' -and $_.Lang -eq $Lang })
    foreach ($v in $altas) { $opciones.Add((New-VozOpcion -Lang $Lang -Key "qwen:$($v.Id)" -Fabrica (Get-VozDeFabrica -Voz $v) -Grupo (T 'alta calidad') -Disponible $puede -Aviso $aviso)) }
    foreach ($v in @($voces | Where-Object { $_.Kind -eq 'propia' })) {
        $opciones.Add((New-VozOpcion -Lang $Lang -Key "qwen:$($v.Id)" -Fabrica (Get-VozDeFabrica -Voz $v) -Grupo (T 'tuya') -Disponible $puede -Aviso $aviso))
    }

    # La voz elegida: la que se pidio; con 'auto', la que se esta usando.
    $r = Resolve-LanguageVoice -Settings $settings -Lang $Lang -Voices $voces -Runtime $conEntorno -VramGB $vramGB -MinVramGB ([double]$settings.QwenMinVramGB)
    $elegida = $(if ((Get-RequestedEngine -Settings $settings -Lang $Lang) -eq 'qwen') { 'qwen:' + (Get-ChosenQwenVoice -Settings $settings -Lang $Lang) }
        elseif ($r.Engine -eq 'qwen') { 'qwen:' + $r.VoiceId }
        else { 'piper:' + (Get-LanguageVoiceName -Settings $settings -Lang $Lang -Default (Get-LanguageDefaultVoice -Catalog $languageCatalog -Lang $Lang)) })
    return @{ Opciones = $opciones; Elegida = (@($opciones | Where-Object { $_.Tag.Key -eq $elegida }) | Select-Object -First 1)
        SoloAlta = $soloAlta; PuedeAlta = $puede; FaltaAlta = ($altas.Count -eq 0); Aviso = $aviso }
}

function Get-NombreDeIdioma {
    param([string]$Lang)
    $nombre = Get-LanguageName -Catalog $languageCatalog -Lang $Lang
    if ((Get-LanguageStatus -Catalog $languageCatalog -Lang $Lang) -eq 'demo') { return "$nombre (demo)" }
    return $nombre
}

function Update-IdiomasVoces {
    # Una fila por idioma instalado, con la voz que usa, y la pagina del idioma
    # que este abierta. Se rehacen enteras tras cada cambio: es barato y no hay
    # estado que se desfase.
    $aj.IdiomasFilas.Children.Clear()
    foreach ($lang in @(Get-IdiomasDeAjustes)) {
        $voz = (Get-VocesDeIdioma -Lang $lang).Elegida
        $abrir = New-AjusteBoton -Estilo 'Abre' -Etiqueta $lang -AlPulsar { param($x, $e) Show-PaginaIdioma -Lang $x.Tag }
        [void]$aj.IdiomasFilas.Children.Add((New-AjusteFila -Nombre (Get-NombreDeIdioma -Lang $lang) -Control $abrir `
                    -Ayuda $(if ($null -ne $voz -and $voz.Tag.Key -like 'piper:*' -and (Test-LeeKokoro $lang)) { (T 'Kokoro; de respaldo, {0}') -f $voz.Content } elseif ($null -ne $voz) { [string]$voz.Content } else { T 'no está la voz elegida' }) -Claves (T 'voz calidad nombre quitar idioma')))
    }
    if ($script:paginaActual -eq 'idioma') { Update-PaginaIdioma }
}

$script:idiomaDePagina = 'es'

function Show-PaginaIdioma {
    param([string]$Lang)
    $script:idiomaDePagina = $Lang
    $script:paginas.idioma.Titulo = Get-NombreDeIdioma -Lang $Lang
    Show-Pagina 'idioma'
}

function Update-PaginaIdioma {
    # La voz de un idioma, la de alta calidad, su nombre y quitarlo.
    $lang = $script:idiomaDePagina
    $v = Get-VocesDeIdioma -Lang $lang
    $caja = $aj.PagIdioma.Children
    while ($caja.Count -gt 1) { $caja.RemoveAt(1) }

    $lista = New-Object Windows.Controls.ComboBox
    $lista.MinWidth = 220
    foreach ($opcion in $v.Opciones) { [void]$lista.Items.Add($opcion) }
    $lista.SelectedItem = $v.Elegida
    $lista.Add_SelectionChanged($script:alElegirVoz)
    Add-ListaEventos $lista
    [void]$caja.Add((New-AjusteFila -Nombre (T 'Voz de este idioma') -Control $lista -Ayuda $(if ($v.SoloAlta) {
                    T 'Este idioma se lee solo con la voz de alta calidad: la voz básica no pasó las pruebas.'
                } else { T 'Las básicas (Piper) van en cualquier equipo; las de alta calidad y las tuyas (Qwen3-TTS), con una tarjeta NVIDIA de 8 GB.' })))

    if ($v.FaltaAlta -and $v.PuedeAlta) {
        $preparar = New-AjusteBoton -Texto (T 'Preparar') -Etiqueta $lang -AlPulsar { param($x, $e) Start-VozAlta -Lang $x.Tag }
        $preparar.IsEnabled = ($null -eq $script:idiomaEnMarcha)
        [void]$caja.Add((New-AjusteFila -Nombre (T 'Voz de alta calidad') -Ayuda (T 'No se descarga nada: usa la tarjeta gráfica unos minutos.') -Control $preparar))
    } elseif (-not $v.PuedeAlta) {
        [void]$caja.Add((New-AjusteFila -Nombre (T 'Voz de alta calidad') -Ayuda $v.Aviso))
    }

    if ($null -ne $v.Elegida) {
        # Vacia, vuelve el nombre de fabrica.
        $texto = New-Object Windows.Controls.TextBox
        $texto.Style = $ajustesVentana.FindResource('Campo')
        $texto.Text = Get-VoiceName -Settings $settings -Key $v.Elegida.Tag.Key -Default $v.Elegida.Tag.Fabrica
        $texto.MaxLength = 40
        $texto.Width = 180
        $texto.VerticalContentAlignment = 'Center'
        [Windows.Automation.AutomationProperties]::SetName($texto, (T 'Nombre de la voz'))
        $guardar = New-AjusteBoton -Texto (T 'Guardar') -Etiqueta @{ Key = $v.Elegida.Tag.Key; Fabrica = $v.Elegida.Tag.Fabrica; Texto = $texto } -AlPulsar {
            param($x, $e)
            $nuevo = ConvertTo-VoiceName -Text $x.Tag.Texto.Text
            if ($nuevo -eq $x.Tag.Fabrica) { $nuevo = '' }
            Save-Ajuste 'VoiceNames' (Get-VoiceNamesUpdate -Settings $settings -Key $x.Tag.Key -Name $nuevo)
            Update-IdiomasVoces
        }
        $guardar.Margin = New-Object Windows.Thickness(6, 0, 0, 0)
        $par = New-Object Windows.Controls.StackPanel
        $par.Orientation = 'Horizontal'
        [void]$par.Children.Add($texto)
        [void]$par.Children.Add($guardar)
        [void]$caja.Add((New-AjusteFila -Nombre (T 'Nombre de la voz') -Ayuda (T 'Es el que se ve en Yomika-Voice. Vacío, vuelve el de fábrica.') -Control $par))
    }

    if ($lang -ne 'es') {
        $quitar = New-AjusteBoton -Texto (T 'Quitar') -Etiqueta $lang -AlPulsar { param($x, $e) Start-CambioDeIdioma -Lang $x.Tag -Agregar $false }
        $quitar.IsEnabled = ($null -eq $script:idiomaEnMarcha)
        [void]$caja.Add((New-AjusteFila -Nombre (T 'Quitar este idioma') -Control $quitar -Ayuda $(if ($lang -eq 'en') {
                        T 'El texto en inglés se leerá con la voz en español.'
                    } else { T 'Borra sus voces, su traducción y su diccionario.' })))
    }
}





# --------------------------------------------------------------------------
# Agregar y quitar idiomas (ADR 0018) con setup.ps1 en segundo plano. Al terminar, el
# lector se reinicia: relee voces, traductores, diccionarios y deteccion.
# --------------------------------------------------------------------------
$script:idiomaEnMarcha = $null
$script:botonesDeIdioma = New-Object System.Collections.Generic.List[object]
$script:idiomaTimer = New-Object Windows.Threading.DispatcherTimer
$script:idiomaTimer.Interval = [timespan]::FromSeconds(1)

function Set-IdiomasNota {
    # Como va lo ultimo que se pidio de idiomas y voces: se ve en sus paginas.
    param([string]$Texto)
    $aj.IdiomasNota.Text = $Texto
    Update-AvisoPagina
}

function Get-TamanoDeIdioma {
    # Lo que bajaria agregar ese idioma en este equipo.
    param([string]$Lang)
    return Get-LanguageDownloadInfo -Catalog $languageCatalog -Lang $Lang `
        -Translation (Test-Path -LiteralPath (Join-Path $paths.TranslateDir 'translateLocally\translateLocally.exe')) `
        -Dictionary (Test-Path -LiteralPath (Join-Path $paths.DictionaryDir 'wikdict-en-es'))
}

function Start-CambioDeIdioma {
    param([string]$Lang, [bool]$Agregar)

    if ($null -ne $script:idiomaEnMarcha) { return }
    $nombre = Get-LanguageName -Catalog $languageCatalog -Lang $Lang
    if ($Agregar) {
        $info = Get-TamanoDeIdioma -Lang $Lang
        $pregunta = (T '¿Agregar {0}? Se bajan unos {1} MB. Licencias: {2}.') -f $nombre, [int][Math]::Ceiling($info.Bytes / 1e6), ($info.Licenses -join ', ')
    } elseif ($Lang -eq 'en') {
        $pregunta = T '¿Quitar la voz en inglés? El texto en inglés se leerá con la voz en español.'
    } else {
        $pregunta = (T '¿Quitar {0}? Se borran sus voces, su traducción y su diccionario.') -f $nombre
    }
    $respuesta = Invoke-SettingsDialog { [Windows.MessageBox]::Show($ajustesVentana, $pregunta, 'Yomika-Voice', 'YesNo', 'Question') }
    if ($respuesta -ne 'Yes') { return }
    $opcion = $(if ($Agregar) { '-AddLanguage' } else { '-RemoveLanguage' })
    try {
        $proceso = Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -PassThru -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $paths.Root 'setup.ps1') + '"'), '-NoStartupPrompt', $opcion, $Lang)
    } catch {
        Set-IdiomasNota ((T 'No se pudo: {0}') -f $_.Exception.Message)
        return
    }
    $script:idiomaEnMarcha = @{ Proceso = $proceso; Lang = $Lang; Opcion = $opcion; Nombre = $nombre }
    foreach ($b in $script:botonesDeIdioma) { $b.IsEnabled = $false }
    Set-IdiomasNota $(if ($Agregar) { (T 'Instalando {0}: puede tardar unos minutos. Al terminar, Yomika-Voice se reinicia.') -f $nombre } else { (T 'Quitando {0}...') -f $nombre })
    Write-DaemonLog ('Idiomas: setup.ps1 {0} {1}.' -f $opcion, $Lang)
    Update-IdiomasVoces
    $script:idiomaTimer.Start()
}

function Start-VozAlta {
    # setup.ps1 -AddQwenVoice en segundo plano: la voz de alta calidad de un
    # idioma, sin descargas. Usa la tarjeta grafica unos minutos (cada voz ya
    # hecha de CustomVoice son unos dos).
    param([string]$Lang)

    if ($null -ne $script:idiomaEnMarcha) { return }
    $nombre = Get-LanguageName -Catalog $languageCatalog -Lang $Lang
    $pregunta = (T '¿Preparar la voz de alta calidad en {0}? No se descarga nada: usa la tarjeta gráfica unos minutos y, mientras, se lee con Piper.') -f $nombre
    $respuesta = Invoke-SettingsDialog { [Windows.MessageBox]::Show($ajustesVentana, $pregunta, 'Yomika-Voice', 'YesNo', 'Question') }
    if ($respuesta -ne 'Yes') { return }
    Start-SetupDeVoz -Arguments @('-AddQwenVoice', $Lang) -Lang $Lang `
        -Nota ((T 'Preparando la voz de alta calidad en {0}: unos minutos.') -f $nombre) `
        -Listo ((T 'Lista la voz de alta calidad en {0}: elígela en su página.') -f $nombre)
}

function Start-SetupDeVoz {
    # setup.ps1 en segundo plano para agregar o preparar una voz. Al terminar
    # no hace falta reiniciar: la voz nueva aparece en la lista.
    param([string[]]$Arguments, [string]$Lang, [string]$Nota, [string]$Listo)

    if ($null -ne $script:idiomaEnMarcha) { return }
    try {
        $proceso = Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -PassThru -ArgumentList (@(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $paths.Root 'setup.ps1') + '"'), '-NoStartupPrompt') + $Arguments)
    } catch {
        Set-IdiomasNota ((T 'No se pudo: {0}') -f $_.Exception.Message)
        return
    }
    $script:idiomaEnMarcha = @{ Proceso = $proceso; Lang = $Lang; Opcion = $Arguments[0]; Nombre = ''; Listo = $Listo }
    foreach ($b in $script:botonesDeIdioma) { $b.IsEnabled = $false }
    Set-IdiomasNota $Nota
    Write-DaemonLog ('Voces: setup.ps1 {0}.' -f $Arguments[0])
    Update-IdiomasVoces
    $script:idiomaTimer.Start()
}

function Show-ArchivoDeAjustes {
    # El cuadro de abrir archivo sobre los ajustes; '' si se cancela.
    param([string]$Titulo, [string]$Filtro)

    $dialogo = New-Object Microsoft.Win32.OpenFileDialog
    $dialogo.Title = $Titulo
    $dialogo.Filter = $Filtro
    if ((Invoke-SettingsDialog { $dialogo.ShowDialog($ajustesVentana) }) -ne $true) { return '' }
    return [string]$dialogo.FileName
}

function Start-AgregarVoz {
    if ($null -ne $script:idiomaEnMarcha) { return }
    $ruta = Show-ArchivoDeAjustes -Titulo (T 'Agregar una voz desde un archivo') -Filtro ((T 'Voz de Piper o de Qwen3-TTS') + '|*.onnx;ajuste.json')
    if (-not $ruta) { return }
    # Lo que se puede saber sin copiar nada, para decir por que no sirve.
    $voz = Get-VoiceImport -Path $ruta -Languages @(Get-IdiomasDeAjustes)
    if ($voz.Error) { Set-IdiomasNota (T $voz.Error); return }
    if ($voz.Kind -eq 'qwen' -and -not (Test-QwenRuntime -QwenVoice $qwenVoice)) { Set-IdiomasNota (T 'Falta Qwen3-TTS: ver Crea tu propia voz.'); return }
    Start-SetupDeVoz -Arguments @('-ImportVoice', ('"' + $ruta + '"')) -Lang $voz.Lang `
        -Nota (T 'Comprobando y agregando la voz...') -Listo (T 'Voz agregada: elígela en la lista.')
}

$script:vozNueva = @{ Grabacion = ''; Modelo = '' }

function Get-NombreDeVozNueva {
    return (ConvertTo-VoiceName -Text $aj.VozNombre.Text).Replace('"', '').TrimEnd('\')
}

function Update-CrearVoz {
    # El boton de crear, solo con todo lo que hace falta.
    $otro = $aj.VozModelo.SelectedIndex -eq 1
    $aj.VozModeloFila.Visibility = Get-Visibilidad $otro
    $aj.BtnVozCrear.IsEnabled = ($null -eq $script:idiomaEnMarcha) -and [bool]$script:vozNueva.Grabacion -and
        [bool](Get-NombreDeVozNueva) -and [bool]$aj.VozPermiso.IsChecked -and
        (-not $otro -or [bool]$script:vozNueva.Modelo)
}

function Start-CrearVoz {
    if ($null -ne $script:idiomaEnMarcha) { return }
    $nombre = Get-NombreDeVozNueva
    $idioma = [string]$aj.VozIdiomas.SelectedItem.Tag
    if (-not $nombre -or -not $idioma -or -not $script:vozNueva.Grabacion) { return }
    $argumentos = @('-NewVoice', $idioma, '-Recording', ('"' + $script:vozNueva.Grabacion + '"'), '-VoiceTitle', ('"' + $nombre + '"'))
    if ($aj.VozModelo.SelectedIndex -eq 1) { $argumentos += @('-BaseModel', ('"' + $script:vozNueva.Modelo + '"')) }
    Show-Pagina 'idiomas'
    Start-SetupDeVoz -Arguments $argumentos -Lang $idioma `
        -Nota ((T 'Creando la voz {0}: alrededor de un minuto. Mientras, se lee con Piper.') -f $nombre) `
        -Listo ((T 'Lista la voz {0}: elígela en la página de tu idioma.') -f $nombre)
}

$script:idiomaTimer.Add_Tick({
    $m = $script:idiomaEnMarcha
    if ($null -eq $m) { $script:idiomaTimer.Stop(); return }
    if (-not $m.Proceso.HasExited) { return }
    $script:idiomaTimer.Stop()
    $script:idiomaEnMarcha = $null
    $codigo = $m.Proceso.ExitCode
    Write-DaemonLog ('Idiomas: setup.ps1 {0} {1} termino con {2}.' -f $m.Opcion, $m.Lang, $codigo)
    if ($codigo -eq 2) {
        [void](Invoke-SettingsDialog { [Windows.MessageBox]::Show($ajustesVentana,
            ((T '{0} se lee, pero falta su traducción o su diccionario. El detalle queda en read_aloud_piper\runtime\setup.log.') -f $m.Nombre), 'Yomika-Voice', 'OK', 'Warning') })
    } elseif ($codigo -ne 0) {
        foreach ($b in $script:botonesDeIdioma) { $b.IsEnabled = $true }
        # Lo que mas falla al crear una voz es la grabacion (muy corta o en otro formato).
        Set-IdiomasNota $(if ($m.Opcion -eq '-NewVoice') {
                T 'No se pudo crear la voz: usa una grabación de 10 a 30 segundos en WAV, FLAC, MP3 u OGG. El detalle queda en read_aloud_piper\runtime\setup.log.'
            } else { T 'No se pudo: el detalle queda en read_aloud_piper\runtime\setup.log.' })
        Update-IdiomasVoces
        return
    }
    if ($m.ContainsKey('Listo')) {
        Set-IdiomasNota $m.Listo
        foreach ($b in $script:botonesDeIdioma) { $b.IsEnabled = $true }
        Update-IdiomasVoces
        return
    }
    Restart-Lector -Motivo 'el cambio de idiomas'
})

# Los idiomas nuevos instalados tambien pueden ser el principal o el segundo.
foreach ($codigoIdioma in @($idiomasActivos | Where-Object { $_ -ne 'es' -and $_ -ne 'en' })) {
    if (@($languageCatalog.Codigos) -notcontains $codigoIdioma) { continue }
    foreach ($grupo in 'Principal', 'Segundo') {
        $opcion = New-Object Windows.Controls.ComboBoxItem
        $opcion.Tag = $codigoIdioma
        $opcion.Content = Get-LanguageName -Catalog $languageCatalog -Lang $codigoIdioma
        [void]$script:controlesAjuste[$grupo].Items.Add($opcion)
    }
    $aj.SegundoFila.Visibility = 'Visible'
}

# "Agregar idioma": los que faltan, con lo que se baja.
$faltantes = @($languageCatalog.Codigos | Where-Object { $_ -and $_ -ne 'es' -and $idiomasActivos -notcontains $_ })
foreach ($codigoIdioma in $faltantes) {
    $boton = New-AjusteBoton -Texto (T 'Agregar') -Etiqueta $codigoIdioma -AlPulsar { param($x, $e) Start-CambioDeIdioma -Lang $x.Tag -Agregar $true }
    [void]$script:botonesDeIdioma.Add($boton)
    [void]$aj.IdiomasNuevos.Children.Add((New-AjusteFila -Nombre (Get-NombreDeIdioma -Lang $codigoIdioma) -Control $boton `
                -Ayuda ((T '{0} MB: voz básica, traducción y diccionario') -f [int][Math]::Ceiling((Get-TamanoDeIdioma -Lang $codigoIdioma).Bytes / 1e6))))
}
[void]$aj.IdiomasNuevos.Children.Add((New-AjusteTexto -Texto $(if ($faltantes.Count -gt 0) { T 'La voz de alta calidad se prepara después, en su idioma. Las voces y los diccionarios son de otros proyectos.' } else { T 'No hay más idiomas por agregar en esta versión.' })))
# El buscador encuentra "Agregar idioma" por el nombre de los que faltan.
$aj.AgregarIdiomaFila.Uid = (@($faltantes | ForEach-Object { Get-NombreDeIdioma -Lang $_ }) -join ' ')
$aj.BtnAgregarIdioma.Add_Click({ $aj.IdiomasNuevosBloque.Visibility = Get-Visibilidad ($aj.IdiomasNuevosBloque.Visibility -ne 'Visible') })
foreach ($codigoIdioma in @(Get-IdiomasDeAjustes)) {
    $opcion = New-Object Windows.Controls.ComboBoxItem
    $opcion.Tag = $codigoIdioma
    $opcion.Content = Get-LanguageName -Catalog $languageCatalog -Lang $codigoIdioma
    [void]$aj.VozIdiomas.Items.Add($opcion)
}
$aj.VozIdiomas.SelectedIndex = 0
[void]$script:botonesDeIdioma.Add($aj.BtnAgregarVoz)
[void]$script:botonesDeIdioma.Add($aj.BtnCrearVoz)
$aj.BtnAgregarVoz.Add_Click({ Start-AgregarVoz })
$aj.BtnCrearVoz.Add_Click({
    if (-not (Test-QwenRuntime -QwenVoice $qwenVoice)) { Set-IdiomasNota (T 'Falta Qwen3-TTS: ver Crea tu propia voz.'); return }
    Show-Pagina 'crearvoz'
})
$aj.BtnVozGrabacion.Add_Click({
    $ruta = Show-ArchivoDeAjustes -Titulo (T 'Elegir la grabación') -Filtro ((T 'Audio') + '|*.wav;*.flac;*.mp3;*.ogg')
    if (-not $ruta) { return }
    $script:vozNueva.Grabacion = $ruta
    Set-FilaAyuda $aj.VozGrabacionFila (Split-Path -Leaf $ruta)
    Update-CrearVoz
})
$aj.BtnVozModelo.Add_Click({
    $ruta = Show-ArchivoDeAjustes -Titulo (T 'Elegir el config.json del modelo') -Filtro ((T 'Modelo Qwen3-TTS') + '|config.json')
    if (-not $ruta) { return }
    $carpeta = Split-Path -Parent $ruta
    $motivo = Test-BaseModelFolder -Dir $carpeta
    $script:vozNueva.Modelo = $(if ($motivo) { '' } else { $carpeta })
    $aj.VozModeloNota.Text = $(if ($motivo) { T $motivo } else { Split-Path -Leaf $carpeta })
    $aj.VozModeloNota.Visibility = 'Visible'
    Update-CrearVoz
})
$aj.VozNombre.Add_TextChanged({ Update-CrearVoz })
$aj.VozPermiso.Add_Checked({ Update-CrearVoz })
$aj.VozPermiso.Add_Unchecked({ Update-CrearVoz })
$aj.VozModelo.Add_SelectionChanged({ Update-CrearVoz })
$aj.BtnVozCrear.Add_Click({ Start-CrearVoz })
Update-IdiomasVoces

# Al elegir en una lista o mover un interruptor: guarda su ajuste y lo aplica.
$script:alElegirOpcion = {
    param($sender, $e)
    if ($script:cargandoAjustes) { return }
    $g = $gruposAjustes[[string]$sender.Tag]
    if ($sender -is [Windows.Controls.CheckBox]) { $v = [bool]$sender.IsChecked }
    elseif ($null -eq $sender.SelectedItem) { return }
    else { $v = ConvertTo-ValorAjuste ([string]$sender.SelectedItem.Tag) $g.Tipo }
    if ($g.Confirmar -and -not (& $g.Confirmar $v)) { Sync-OpcionesAjuste ([string]$sender.Tag); return }
    if ($g.Clave -ne '') { Save-Ajuste $g.Clave $v }
    if ($g.Tambien) { Save-Ajuste $g.Tambien $v }
    if ($g.Aplicar) { & $g.Aplicar $v }
    Update-Secciones
}

# --------------------------------------------------------------------------
# Una voz que en este equipo tarda mas que su audio (lib\ReadAloud.Voices.ps1):
# el aviso y "Usar la voz mas rapida". Si la mas rapida no esta instalada, la
# baja setup.ps1 -AddVoice en segundo plano (unos 60 MB) y la mide.
# --------------------------------------------------------------------------
$script:vozConsejos = @()
$script:vozBajando = $null
$script:vozBajandoTimer = New-Object Windows.Threading.DispatcherTimer
$script:vozBajandoTimer.Interval = [timespan]::FromSeconds(1)

function Update-VozAviso {
    Update-VozBasicaNota
    if ($null -ne $script:vozBajando) { return }
    $voces = @{ es = [string]$settings.VoiceEs; en = [string]$settings.VoiceEn }
    $nombres = @(Get-ChildItem -LiteralPath $paths.VoicesDir -Filter '*.onnx' -ErrorAction SilentlyContinue | ForEach-Object { $_.BaseName })
    $script:vozConsejos = @(Get-SlowVoiceAdvice -Voices $voces -Speeds (Read-VoiceSpeeds -Path $paths.VoiceSpeedFile) -Installed $nombres)
    $aj.VozLentaFila.Visibility = Get-Visibilidad ($script:vozConsejos.Count -gt 0)
    if ($script:vozConsejos.Count -eq 0) { return }
    $lineas = foreach ($c in $script:vozConsejos) {
        (T 'En este equipo, la voz {0} tarda {1:N1} veces lo que dura su audio: la lectura espera entre frases. La más rápida es {2}.') -f (Get-VozEtiqueta -Nombre $c.Voice), [double]$c.Factor, (Get-VozEtiqueta -Nombre $c.Faster)
    }
    Set-FilaAyuda $aj.VozLentaFila ($lineas -join "`n")
    $aj.BtnVozRapida.IsEnabled = $true
}

function Set-VozElegida {
    # Pasa un idioma a otra voz (ya instalada): el ajuste, su pagina y los
    # procesos de voz.
    param([string]$Lang, [string]$Nombre)

    Save-VozIdioma $Lang $Nombre
    Update-IdiomasVoces
    Request-SynthApply
    Write-DaemonLog ('Voz mas rapida: {0} pasa a {1}.' -f $Lang, $Nombre)
}

function Start-VozRapida {
    # El boton: cada voz lenta pasa a la mas rapida. Solo se elige al momento
    # una que ya se midio aqui (asi se sabe que carga): la que falta, o la que
    # esta pero nunca se midio, pasa antes por setup.ps1 -AddVoice, que la
    # comprueba (sha256), la mide y sale con 1 si no genera audio. Una a la
    # vez; al terminar, se elige y se sigue con el resto.
    foreach ($c in @($script:vozConsejos)) {
        if ($c.FasterInstalled -and [double]$c.FasterFactor -ge 0) {
            Set-VozElegida -Lang $c.Lang -Nombre $c.Faster
            continue
        }
        $setup = Join-Path $paths.Root 'setup.ps1'
        try {
            $proceso = Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -PassThru -ArgumentList @(
                '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $setup + '"'), '-NoStartupPrompt', '-AddVoice', $c.Faster)
        } catch {
            Set-FilaAyuda $aj.VozLentaFila ((T 'No se pudo bajar la voz: {0}') -f $_.Exception.Message)
            return
        }
        $script:vozBajando = @{ Proceso = $proceso; Consejo = $c }
        $aj.BtnVozRapida.IsEnabled = $false
        Set-FilaAyuda $aj.VozLentaFila $(if ($c.FasterInstalled) { (T 'Comprobando y midiendo la voz {0}...') -f (Get-VozEtiqueta -Nombre $c.Faster) } else { (T 'Bajando la voz {0} (unos 60 MB) y midiéndola...') -f (Get-VozEtiqueta -Nombre $c.Faster) })
        Write-DaemonLog ('Voz mas rapida: se baja {0}.' -f $c.Faster)
        $script:vozBajandoTimer.Start()
        return
    }
    Update-VozAviso
}

$script:vozBajandoTimer.Add_Tick({
    $b = $script:vozBajando
    if ($null -eq $b) { $script:vozBajandoTimer.Stop(); return }
    if (-not $b.Proceso.HasExited) { return }
    $script:vozBajandoTimer.Stop()
    $script:vozBajando = $null
    $codigo = $b.Proceso.ExitCode
    Write-DaemonLog ('Voz mas rapida: setup.ps1 -AddVoice {0} termino con {1}.' -f $b.Consejo.Faster, $codigo)
    if ($codigo -eq 0) {
        Set-VozElegida -Lang $b.Consejo.Lang -Nombre $b.Consejo.Faster
        Update-VozAviso
        # Quedaba otra voz lenta: sigue con esa.
        if ($script:vozConsejos.Count -gt 0) { Start-VozRapida }
    } else {
        Update-VozAviso
        Set-FilaAyuda $aj.VozLentaFila (T 'No se pudo bajar la voz: el detalle queda en read_aloud_piper\runtime\setup.log.')
    }
})

$aj.BtnVozRapida.Add_Click({ Start-VozRapida })

# "Alta" comparte clave con "alta" (la calidad de las voces de Piper, en
# minuscula) en la tabla de textos, que no distingue mayusculas.
if ((Get-UiLanguage) -eq 'en') { $aj.TradAlta.Content = 'High' }

# Los modelos de lenguaje del catalogo. Update-TraduccionPanel deja a la vista
# solo los instalados.
$nombresModelo = @{ 'hymt2-1.8b' = 'Hy-MT2 1.8B'; 'hymt2-7b' = 'Hy-MT2 7B'; 'translategemma-4b' = 'TranslateGemma 4B' }
foreach ($modelo in @(Get-TranslatorCatalog | Where-Object { $_.Engine -eq 'llama' })) {
    $opcion = New-Object Windows.Controls.ComboBoxItem
    $opcion.Tag = [string]$modelo.Id
    $opcion.Content = $(if ($nombresModelo.ContainsKey($modelo.Id)) { $nombresModelo[$modelo.Id] } else { [string]$modelo.Id })
    $opcion.Visibility = 'Collapsed'
    [void]$script:controlesAjuste.TradModelo.Items.Add($opcion)
}

foreach ($grupo in @($script:controlesAjuste.Keys)) {
    $g = $gruposAjustes[$grupo]
    $control = $script:controlesAjuste[$grupo]
    Set-ControlAjuste -Grupo $grupo -Valor $(if ($g.Clave -eq '') { $g.Defecto } else { $settings[$g.Clave] })
    if ($control -is [Windows.Controls.CheckBox]) {
        $control.Add_Checked($script:alElegirOpcion)
        $control.Add_Unchecked($script:alElegirOpcion)
    } else { $control.Add_SelectionChanged($script:alElegirOpcion) }
}

# --------------------------------------------------------------------------
# Deslizadores.
#
# Un clic en la pista lleva la perilla a ese punto (IsMoveToPointEnabled en el
# XAML) y, con el botón pulsado, la perilla sigue al ratón. Antes un clic movía
# el valor un paso grande hacia el clic (LargeChange, 1 por defecto): en una
# pausa de 0 a 1 s lo mandaba a un extremo y el clic siguiente lo devolvía.
# --------------------------------------------------------------------------
foreach ($deslizador in @($aj.Opacidad, $aj.Fuente, $aj.PanelAlto, $aj.PanelAncho, $aj.PausaFrase, $aj.PausaParrafo)) {
    Enable-SliderTrackDrag $deslizador
}

function Format-Segundos {
    param([double]$Valor)
    return ($Valor.ToString('0.00', $invariante) + ' s')
}

$aj.Opacidad.Add_ValueChanged({
    $v = [Math]::Round($aj.Opacidad.Value, 2)
    $aj.OpacidadValor.Text = '{0} %' -f [int]($v * 100)
    if ($script:cargandoAjustes) { return }
    # Se ve al momento: con el panel abierto, el reproductor esta en reposo.
    $script:opacidadReposo = $v
    if (-not $window.IsActive) { $window.Opacity = $v }
    Save-Ajuste 'PlayerOpacity' $v
})

$aj.Fuente.Add_ValueChanged({
    $v = [Math]::Round($aj.Fuente.Value)
    $aj.FuenteValor.Text = "$v pt"
    if ($script:cargandoAjustes) { return }
    Set-TextFont $v
    Save-Ajuste 'TextFontSize' $v
})

$aj.PanelAlto.Add_ValueChanged({
    $v = [Math]::Round($aj.PanelAlto.Value)
    $aj.PanelAltoValor.Text = "$v px"
    if ($script:cargandoAjustes) { return }
    Set-PanelSize -Alto $v
})

$aj.PanelAncho.Add_ValueChanged({
    $v = [Math]::Round($aj.PanelAncho.Value)
    $aj.PanelAnchoValor.Text = "$v px"
    if ($script:cargandoAjustes) { return }
    Set-PanelSize -Ancho $v
})

$aj.PausaFrase.Add_ValueChanged({
    $v = [Math]::Round($aj.PausaFrase.Value, 2)
    $aj.PausaFraseValor.Text = Format-Segundos $v
    if ($script:cargandoAjustes) { return }
    Save-Ajuste 'SentenceSilence' $v
    Request-SynthApply
})

$aj.PausaParrafo.Add_ValueChanged({
    $v = [Math]::Round($aj.PausaParrafo.Value, 2)
    $aj.PausaParrafoValor.Text = Format-Segundos $v
    if ($script:cargandoAjustes) { return }
    Save-Ajuste 'PauseParagraph' $v
})

# --------------------------------------------------------------------------
# Paginas: una por categoria del menu y tres mas que se abren desde una fila
# (Padre). El buscador las apila y esconde las filas que no coinciden.
# --------------------------------------------------------------------------
$script:paginas = [ordered]@{}
foreach ($p in @(
        @{ Id = 'apariencia'; Panel = $aj.PagApariencia; Titulo = (T 'Apariencia') }
        @{ Id = 'idiomas'; Panel = $aj.PagIdiomas; Titulo = (T 'Idiomas y voces') }
        @{ Id = 'idioma'; Panel = $aj.PagIdioma; Titulo = ''; Padre = 'idiomas' }
        @{ Id = 'crearvoz'; Panel = $aj.PagCrearVoz; Titulo = (T 'Crear una voz'); Padre = 'idiomas' }
        @{ Id = 'lectura'; Panel = $aj.PagLectura; Titulo = (T 'Lectura') }
        @{ Id = 'traduccion'; Panel = $aj.PagTraduccion; Titulo = (T 'Traducción') }
        @{ Id = 'diccionario'; Panel = $aj.PagDiccionario; Titulo = (T 'Diccionario y Anki') }
        @{ Id = 'pronunciacion'; Panel = $aj.PagPronunciacion; Titulo = (T 'Pronunciación') }
        @{ Id = 'atajos'; Panel = $aj.PagAtajos; Titulo = (T 'Atajos de teclado') }
        @{ Id = 'equipo'; Panel = $aj.PagEquipo; Titulo = (T 'Modelos y equipo') }
        @{ Id = 'descargas'; Panel = $aj.PagDescargas; Titulo = (T 'Descargas y reparación'); Padre = 'equipo' }
        @{ Id = 'acerca'; Panel = $aj.PagAcerca; Titulo = (T 'Acerca de') })) {
    # Su nombre encima, solo entre los resultados del buscador.
    $p.Encabezado = New-AjusteTexto -Texto $p.Titulo -Estilo 'Seccion'
    $p.Encabezado.Visibility = 'Collapsed'
    $p.Panel.Children.Insert(0, $p.Encabezado)
    $script:paginas[$p.Id] = $p
}
$script:paginaActual = 'apariencia'

Initialize-Descargas

$script:cambiandoPagina = $false

function Show-Pagina {
    param([string]$Id)

    $script:paginaActual = $Id
    # Borrar la busqueda vuelve a llamar aqui (TextChanged).
    if ($aj.Busqueda.Text -ne '') { $aj.Busqueda.Text = ''; return }
    $pagina = $script:paginas[$Id]
    foreach ($p in $script:paginas.Values) {
        $p.Panel.Visibility = Get-Visibilidad ($p.Id -eq $Id)
        $p.Encabezado.Visibility = 'Collapsed'
    }
    $aj.SinResultados.Visibility = 'Collapsed'
    $aj.PaginaTitulo.Text = $pagina.Titulo
    $aj.BtnVolver.Visibility = Get-Visibilidad ([bool]$pagina.Padre)
    if ($pagina.Padre) { $aj.BtnVolver.Content = [string][char]0x2039 + ' ' + $script:paginas[$pagina.Padre].Titulo }
    $categoria = $(if ($pagina.Padre) { $pagina.Padre } else { $Id })
    $script:cambiandoPagina = $true
    try { foreach ($boton in $aj.Menu.Children) { $boton.IsChecked = ($boton.Tag -eq $categoria) } } finally { $script:cambiandoPagina = $false }

    # Lo que tarda o cambia solo, al abrir su pagina.
    switch ($Id) {
        'idioma'        { Update-PaginaIdioma }
        'crearvoz'      { Update-CrearVoz }
        'pronunciacion' { Update-DicLista }
        'traduccion'    { Request-LimitesEquipo }
        'descargas'     { Update-Descargas }
    }
    Update-Secciones
    Update-AvisoPagina
    $aj.Scroll.ScrollToTop()
}

function Get-FilasDePagina {
    # Titulos, filas y bloques de una pagina, tambien los que se arman en codigo.
    param($Panel)
    foreach ($hijo in $Panel.Children) {
        if ($hijo -is [Windows.Controls.StackPanel]) { Get-FilasDePagina $hijo } else { $hijo }
    }
}

function Update-Secciones {
    # Un titulo sin ninguna fila a la vista se esconde con ellas.
    if ($aj.Busqueda.Text -ne '') { return }
    $pagina = $script:paginas[$script:paginaActual]
    $titulo = $null
    $hay = $false
    foreach ($nodo in @(Get-FilasDePagina $pagina.Panel)) {
        if ($nodo -is [Windows.Controls.TextBlock]) {
            if ([object]::ReferenceEquals($nodo, $pagina.Encabezado) -or $nodo.Style -ne $ajustesVentana.FindResource('Seccion')) { continue }
            if ($null -ne $titulo) { $titulo.Visibility = Get-Visibilidad $hay }
            $titulo = $nodo
            $hay = $false
        } elseif ($nodo.Visibility -eq 'Visible') { $hay = $true }
    }
    if ($null -ne $titulo) { $titulo.Visibility = Get-Visibilidad $hay }
}

function Update-AvisoPagina {
    $aj.IdiomasNota.Visibility = Get-Visibilidad ($aj.Busqueda.Text -eq '' -and $aj.IdiomasNota.Text -ne '' -and $script:paginaActual -in 'idiomas', 'idioma', 'crearvoz')
}

function ConvertTo-TextoBusqueda {
    # Sin tildes ni mayusculas: "traduccion" encuentra "Traducción".
    param([string]$Texto)
    return ([regex]::Replace($Texto.Normalize([Text.NormalizationForm]::FormD), '\p{Mn}', '')).ToLowerInvariant()
}

function Get-TextoDeFila {
    # Por lo que se encuentra una fila: su nombre, su explicacion, sus opciones
    # y las palabras de Uid.
    param($Fila)
    $partes = @([string]$Fila.Header, [Windows.Automation.AutomationProperties]::GetHelpText($Fila), [string]$Fila.Uid)
    if ($Fila.Content -is [Windows.Controls.ComboBox]) { $partes += @($Fila.Content.Items | ForEach-Object { [string]$_.Content }) }
    return (ConvertTo-TextoBusqueda ($partes -join ' '))
}

function Show-Busqueda {
    # Las filas de todas las paginas que llevan todas las palabras escritas.
    $palabras = @((ConvertTo-TextoBusqueda $aj.Busqueda.Text) -split '\s+' | Where-Object { $_ })
    $alguna = $false
    if ($palabras.Count -gt 0) { Update-Descargas }
    foreach ($pagina in $script:paginas.Values) {
        if ($pagina.Id -in 'idioma', 'crearvoz') { $pagina.Panel.Visibility = 'Collapsed'; continue }
        $encontradas = $false
        foreach ($nodo in @(Get-FilasDePagina $pagina.Panel)) {
            if ($nodo -is [Windows.Controls.TextBlock]) {
                if ($palabras.Count -gt 0) { $nodo.Visibility = 'Collapsed' }
                continue
            }
            if ($palabras.Count -eq 0) { $nodo.Tag = $null; continue }
            $coincide = $nodo -is [Windows.Controls.HeaderedContentControl] -and $nodo.Visibility -eq 'Visible'
            if ($coincide) {
                $texto = Get-TextoDeFila $nodo
                foreach ($palabra in $palabras) { if ($texto.IndexOf($palabra, [StringComparison]::Ordinal) -lt 0) { $coincide = $false; break } }
            }
            $nodo.Tag = $(if ($coincide) { $null } else { 'oculta' })
            $encontradas = $encontradas -or $coincide
        }
        if ($palabras.Count -gt 0) {
            $pagina.Encabezado.Visibility = Get-Visibilidad $encontradas
            $pagina.Panel.Visibility = Get-Visibilidad $encontradas
            $alguna = $alguna -or $encontradas
        }
    }
    if ($palabras.Count -eq 0) { Show-Pagina $script:paginaActual; return }
    $aj.SinResultados.Visibility = Get-Visibilidad (-not $alguna)
    $aj.PaginaTitulo.Text = T 'Resultados'
    $aj.BtnVolver.Visibility = 'Collapsed'
    $script:cambiandoPagina = $true
    try { foreach ($boton in $aj.Menu.Children) { $boton.IsChecked = $false } } finally { $script:cambiandoPagina = $false }
    Update-AvisoPagina
    $aj.Scroll.ScrollToTop()
}

foreach ($boton in $aj.Menu.Children) {
    $boton.Add_Checked({ param($x, $e) if (-not $script:cambiandoPagina) { Show-Pagina ([string]$x.Tag) } })
    # Desde una subpagina, su categoria ya esta marcada: el clic vuelve a ella.
    $boton.Add_Click({ param($x, $e) if ($script:paginaActual -ne [string]$x.Tag) { Show-Pagina ([string]$x.Tag) } })
}
function Invoke-FilaAbre {
    # Un clic en cualquier parte de una fila con flecha es un clic en la flecha.
    # El de la propia flecha no llega aqui: el boton ya lo dio por atendido.
    param($Origen)
    $abre = $ajustesVentana.FindResource('FilaAbre')
    while ($Origen -is [Windows.DependencyObject] -and $Origen -ne $aj.Paginas) {
        if ($Origen -is [Windows.Controls.HeaderedContentControl] -and $Origen.Style -eq $abre) {
            $boton = $Origen.Content
            if ($Origen.IsEnabled -and $boton.IsEnabled) { $boton.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
            return $true
        }
        $Origen = [Windows.Media.VisualTreeHelper]::GetParent($Origen)
    }
    return $false
}
$aj.Paginas.Add_MouseLeftButtonUp({ param($x, $e) if (Invoke-FilaAbre $e.OriginalSource) { $e.Handled = $true } })
$aj.BtnVolver.Add_Click({ Show-Pagina $script:paginas[$script:paginaActual].Padre })
$aj.Busqueda.Add_TextChanged({ if ($aj.Busqueda.Text.Trim() -eq '' -and $aj.Busqueda.Text -ne '') { return }; Show-Busqueda })

# --------------------------------------------------------------------------
# Ventana.
# --------------------------------------------------------------------------
function Show-SettingsWindow {
    # Sin -Mostrar, la tuerca la abre y la cierra; con -Mostrar (acceso directo
    # del escritorio, orden 'settings') solo la muestra y la trae al frente. Con
    # -Pagina, en esa pagina; si no, en la ultima que se vio.
    param([switch]$Mostrar, [string]$Pagina = '')

    if ($Pagina -and -not $script:paginas.Contains($Pagina)) { $Pagina = '' }
    if ($ajustesVentana.IsVisible) {
        if ($Pagina) { Show-Pagina $Pagina }
        if ($Mostrar) { [void]$ajustesVentana.Activate(); return }
        $ajustesVentana.Hide()
        return
    }

    $script:cargandoAjustes = $true
    try {
        $aj.TradGlosario.Text = $settings.TranslateGlossary -join [Environment]::NewLine
        $aj.TradGlosarioEstado.Text = ''
        $aj.Opacidad.Value = $script:opacidadReposo
        $aj.Fuente.Value = $script:fuente
        $aj.PanelAncho.Minimum = $script:barLayout.MinWidth
        $aj.PanelAlto.Value = $(if ($script:panelAlto -gt 0) { $script:panelAlto } else { $ui.TextPanel.Height })
        $aj.PanelAncho.Value = $script:barLayout.Width
        $aj.PausaFrase.Value = [double]$settings.SentenceSilence
        $aj.PausaParrafo.Value = [double]$settings.PauseParagraph
    } finally {
        $script:cargandoAjustes = $false
    }
    Update-IdiomasVoces
    Update-MotorNota
    Update-RendimientoNota
    Update-PerfilNota
    Update-VozAviso
    Update-TraduccionPanel
    Update-DiccionarioAjuste
    Update-AnkiRuta
    Update-AcercaCreditos
    Update-AtajosLista
    $aj.VersionFila.Header = 'Yomika-Voice ' + (Get-ReadAloudVersion -Root $paths.Root)
    Show-Pagina $(if ($Pagina) { $Pagina } else { $script:paginaActual })

    $area = [Windows.SystemParameters]::WorkArea
    # En una pantalla chica, o con Windows al 150 %, la ventana se encoge.
    $aj.Marco.Width = [Math]::Min(800, $area.Width - 40)
    $aj.Marco.Height = [Math]::Min(600, $area.Height - 40)
    $ajustesVentana.Show()
    $ajustesVentana.UpdateLayout()

    # Encima del reproductor y alineada con su borde derecho, para no taparlo
    # y ver los cambios en el. Si arriba no cabe, a su izquierda, con los
    # bordes de abajo alineados. Y si tampoco, donde quepa en el escritorio.
    $ancho = $ajustesVentana.ActualWidth
    $alto = $ajustesVentana.ActualHeight
    $izquierda = $window.Left + $window.ActualWidth - $ancho
    $arriba = $window.Top - $alto
    if ($arriba -lt $area.Top) {
        $izquierda = $window.Left - $ancho
        $arriba = $window.Top + $window.ActualHeight - $alto
    }
    if (-not $window.IsVisible) {
        $izquierda = $area.Right - $ajustesVentana.ActualWidth - 12
        $arriba = $area.Bottom - $ajustesVentana.ActualHeight - 12
    }
    $ajustesVentana.Left = [Math]::Max($area.Left, [Math]::Min($izquierda, $area.Right - $ajustesVentana.ActualWidth))
    $ajustesVentana.Top = [Math]::Max($area.Top, [Math]::Min($arriba, $area.Bottom - $ajustesVentana.ActualHeight))
    $ajustesVentana.Activate() | Out-Null
}

$aj.Cerrar.Add_Click({ $ajustesVentana.Hide() })
$ajustesVentana.Add_Closing({ param($sender, $e); $e.Cancel = $true; $ajustesVentana.Hide() })
$ajustesVentana.Add_KeyDown({
    # Escape: primero borra la busqueda; sin ella, cierra.
    param($sender, $e)
    if ($e.Key -ne 'Escape') { return }
    if ($aj.Busqueda.Text -ne '') { $aj.Busqueda.Text = '' } else { $ajustesVentana.Hide() }
})
foreach ($barra in $aj.Titulo, $aj.TituloMenu) { $barra.Add_MouseLeftButtonDown({ try { $ajustesVentana.DragMove() } catch { } }) }

# --------------------------------------------------------------------------
# Atajos y "Acerca de". La red solo se toca al pulsar "Buscar actualizaciones"
# y "Descargar e instalar"; Yomika-Voice no consulta nada por su cuenta.
# --------------------------------------------------------------------------
# --------------------------------------------------------------------------
# Atajos: cada accion es un boton con su combinacion. Al hacer clic se graba la
# siguiente combinacion que se pulse. Mientras se graba, los atajos globales se
# sueltan: si no, pulsar el actual lo activaria en vez de grabarlo.
# --------------------------------------------------------------------------
$script:grabandoAtajo = $null

function Get-HotkeyMap {
    return (Get-ConfiguredHotkeys $settings)
}

function Register-HotkeyMap {
    # Registra un mapa accion -> texto y deja el informe donde lo lee el pulso.
    param($Mapa)
    $script:hotkeyReport = Register-ReadAloudHotkeys -Handle $hotkeyHandle -Hotkeys $Mapa
    $leer = $script:hotkeyReport | Where-Object { $_.Action -eq 'read' -and $_.Active } | Select-Object -First 1
    if ($script:tray) { $script:tray.Text = $(if ($leer) { 'Yomika-Voice - {0} para leer' -f $leer.Text } else { 'Yomika-Voice' }) }
}

function Update-AtajosLista {
    $acciones = Get-HotkeyActions
    $aj.AtajosFilas.Children.Clear()
    $fallidos = New-Object System.Collections.Generic.List[string]
    $conAltGr = New-Object System.Collections.Generic.List[string]

    foreach ($e in $script:hotkeyReport) {
        $nombre = T $acciones[$e.Action].Label
        $boton = New-Object Windows.Controls.Button
        $boton.MinWidth = 170
        $boton.Tag = $e.Action
        $boton.Padding = '10,5,10,5'
        $boton.FontFamily = 'Consolas'
        $boton.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'T_14FFFFFF')
        if ($e.Active) {
            $boton.Content = $e.Text
        } elseif ($e.Reason -eq 'disabled') {
            $boton.Content = (T '(desactivado)')
        } elseif ($e.Reason -eq 'altgr') {
            $boton.Content = $e.Text + '  !'
            $boton.ToolTip = ((T 'En tu teclado, esta combinación escribe {0} (AltGr)') -f $e.Writes)
            $conAltGr.Add(('{0} ({1})' -f $e.Text, $e.Writes))
        } else {
            $boton.Content = $e.Text + '  !'
            $boton.ToolTip = (T 'Otro programa usa ya este atajo')
            $fallidos.Add($e.Text)
        }
        [Windows.Automation.AutomationProperties]::SetName($boton, ((T '{0}: {1}. Haz clic para cambiarlo.') -f $nombre, $boton.Content))
        $boton.Add_Click({ param($sender, $e2) Start-HotkeyRecording $sender })
        [void]$aj.AtajosFilas.Children.Add((New-AjusteFila -Nombre $nombre -Control $boton -Claves (T 'atajo tecla')))
    }

    $avisos = New-Object System.Collections.Generic.List[string]
    if ($fallidos.Count -gt 0) {
        $avisos.Add((T 'Otro programa usa ya: ') + ($fallidos -join ', ') + (T '. Elige otra combinación para esos atajos.'))
    }
    if ($conAltGr.Count -gt 0) {
        $avisos.Add((T 'En tu teclado escriben un carácter (AltGr): ') + ($conAltGr -join ', ') + (T '. Elige otra combinación para esos atajos.'))
    }
    if ($avisos.Count -gt 0) {
        $aj.AtajosAviso.Text = ($avisos -join ' ')
        $aj.AtajosAviso.Visibility = 'Visible'
    } else {
        $aj.AtajosAviso.Visibility = 'Collapsed'
    }
}

function Stop-HotkeyRecording {
    # Termina la grabacion (con o sin cambio) y vuelve a registrar los atajos.
    param([string]$Aviso = '')
    if ($null -eq $script:grabandoAtajo) { return }
    $script:grabandoAtajo = $null
    Register-HotkeyMap (Get-HotkeyMap)
    Update-AtajosLista
    if ($Aviso) { $aj.AtajosAviso.Text = $Aviso; $aj.AtajosAviso.Visibility = 'Visible' }
}

function Start-HotkeyRecording {
    param($Boton)
    if ($null -ne $script:grabandoAtajo) { Stop-HotkeyRecording }
    Unregister-ReadAloudHotkeys -Handle $hotkeyHandle -Report $script:hotkeyReport
    $script:grabandoAtajo = [string]$Boton.Tag
    $Boton.Content = (T 'Pulsa la combinación...')
    $aj.AtajosAviso.Visibility = 'Collapsed'
    [void]$Boton.Focus()
}

function Set-HotkeyFromRecording {
    param([string]$Texto)
    $accion = $script:grabandoAtajo
    $clave = (Get-HotkeyActions)[$accion].Setting
    $mapa = Get-HotkeyMap
    $mapa[$accion] = $Texto

    if ($Texto -ne '') {
        $revision = Test-HotkeySet $mapa | Where-Object { $_.Action -eq $accion }
        if ($revision.Problem -eq 'reserved') { Stop-HotkeyRecording (T 'Esa combinación la usa Windows o casi todos los programas: elige otra.'); return }
        if ($revision.Problem -eq 'duplicate') { Stop-HotkeyRecording (T 'Esa combinación ya está en otra acción: elige otra.'); return }
        if ($revision.Problem -ne '') { Stop-HotkeyRecording (T 'Esa combinación no sirve como atajo.'); return }
    }

    # Se prueba antes de guardar: si otro programa la tiene, se queda la anterior.
    $informe = Register-ReadAloudHotkeys -Handle $hotkeyHandle -Hotkeys $mapa
    $mio = $informe | Where-Object { $_.Action -eq $accion }
    Unregister-ReadAloudHotkeys -Handle $hotkeyHandle -Report $informe
    if ($Texto -ne '' -and -not $mio.Active) {
        if ($mio.Reason -eq 'altgr') {
            Stop-HotkeyRecording ((T 'En tu teclado, {0} escribe {1} (AltGr): elige otra combinación.') -f $Texto, $mio.Writes)
        } else {
            Stop-HotkeyRecording ((T 'Otro programa ya usa {0}: elige otra combinación.') -f $Texto)
        }
        return
    }

    Save-Ajuste $clave $Texto
    Stop-HotkeyRecording
}

$ajustesVentana.Add_PreviewKeyDown({
    param($sender, $e)
    if ($null -eq $script:grabandoAtajo) { return }

    $tecla = $e.Key
    if ($tecla -eq [Windows.Input.Key]::System) { $tecla = $e.SystemKey }
    if ($tecla -in @('LeftCtrl', 'RightCtrl', 'LeftAlt', 'RightAlt', 'LeftShift', 'RightShift', 'LWin', 'RWin', 'None', 'DeadCharProcessed')) {
        $e.Handled = $true
        return
    }
    $e.Handled = $true

    $mods = [Windows.Input.Keyboard]::Modifiers
    if ($tecla -eq 'Escape' -and $mods -eq 'None') { Stop-HotkeyRecording; return }
    if (($tecla -eq 'Delete' -or $tecla -eq 'Back') -and $mods -eq 'None') { Set-HotkeyFromRecording ''; return }

    $m = 0
    if ($mods -band [Windows.Input.ModifierKeys]::Alt) { $m = $m -bor 1 }
    if ($mods -band [Windows.Input.ModifierKeys]::Control) { $m = $m -bor 2 }
    if ($mods -band [Windows.Input.ModifierKeys]::Shift) { $m = $m -bor 4 }
    if ($mods -band [Windows.Input.ModifierKeys]::Windows) { $m = $m -bor 8 }

    $vk = [Windows.Input.KeyInterop]::VirtualKeyFromKey($tecla)
    $texto = ConvertTo-HotkeyText -Vk $vk -Modifiers $m
    if ($texto -eq '') { Stop-HotkeyRecording (T 'Esa tecla (o sin Ctrl, Alt o Mayús) no sirve como atajo: prueba otra.'); return }
    Set-HotkeyFromRecording $texto
})

# Si se sale de la ventana a medias, se deja todo como estaba.
function Invoke-SettingsDialog {
    param([scriptblock]$Show)

    $script:dialogoAjustesAbierto = $true
    try { & $Show } finally { $script:dialogoAjustesAbierto = $false }
}
if (-not ('ReadAloud.SettingsPointer' -as [type])) {
    Add-Type -Namespace ReadAloud -Name SettingsPointer -MemberDefinition @"
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern short GetAsyncKeyState(int key);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern System.IntPtr GetForegroundWindow();
"@
}
# Pulsar la tuerca con Ajustes a la vista activa el reproductor, y Ajustes se
# cierra antes de que llegue el clic: sin esto el clic la volvia a abrir. Al
# bajar el boton se anota si acaba de cerrarse, y ese clic no la abre.
$script:ajustesOcultaDesde = [Diagnostics.Stopwatch]::new()
$script:ajustesClicGastado = $false
function Hide-SettingsOutside {
    if ($ajustesVentana.IsVisible) { $script:ajustesOcultaDesde.Restart() }
    $ajustesVentana.Hide()
}
function Set-SettingsButtonDown {
    param([bool]$Over)
    $script:ajustesClicGastado = $Over -and $script:ajustesOcultaDesde.IsRunning -and $script:ajustesOcultaDesde.ElapsedMilliseconds -lt 400
}
function Invoke-SettingsButton {
    $gastado = $script:ajustesClicGastado
    $script:ajustesClicGastado = $false
    if (-not $gastado) { Show-SettingsWindow }
}
$script:ajustesFueraTimer = New-Object Windows.Threading.DispatcherTimer
$script:ajustesFueraTimer.Interval = [TimeSpan]::FromMilliseconds(25)
$script:ajustesFueraTimer.Add_Tick({
    $frente = [ReadAloud.SettingsPointer]::GetForegroundWindow()
    $pulsado = (([ReadAloud.SettingsPointer]::GetAsyncKeyState(1) -bor
                 [ReadAloud.SettingsPointer]::GetAsyncKeyState(2)) -band 0x8000) -ne 0
    if ($ajustesVentana.IsVisible -and -not $script:dialogoAjustesAbierto -and -not $script:listaAbierta) {
        $hwnd = (New-Object Windows.Interop.WindowInteropHelper($ajustesVentana)).Handle
        $cambio = $frente -ne $script:ajustesFrente -and $frente -ne $hwnd
        if ($cambio -or ($pulsado -and -not $script:ajustesRatonPulsado)) {
            $cursor = [Windows.Forms.Cursor]::Position
            $punto = $ajustesVentana.PointFromScreen([Windows.Point]::new($cursor.X, $cursor.Y))
            if ($punto.X -lt 0 -or $punto.Y -lt 0 -or
                $punto.X -ge $ajustesVentana.ActualWidth -or $punto.Y -ge $ajustesVentana.ActualHeight) {
                Hide-SettingsOutside
            }
        }
    }
    $script:ajustesFrente = $frente
    $script:ajustesRatonPulsado = $pulsado
})
$ajustesVentana.Add_IsVisibleChanged({
    if ($ajustesVentana.IsVisible) {
        $script:ajustesFrente = [ReadAloud.SettingsPointer]::GetForegroundWindow()
        $script:ajustesRatonPulsado = $true
        $script:ajustesFueraTimer.Start()
    } else {
        $script:ajustesFueraTimer.Stop()
    }
})

$ajustesVentana.Add_Deactivated({
    Stop-HotkeyRecording
    if (-not $script:dialogoAjustesAbierto) { Hide-SettingsOutside }
})
# El reproductor puede recibir clics sin activar su ventana.
$window.Add_PreviewMouseDown({
    Set-SettingsButtonDown $ui.BtnSettings.IsMouseOver
    if ($ajustesVentana.IsVisible -and -not $ui.BtnSettings.IsMouseOver) {
        $ajustesVentana.Hide()
    }
})

$aj.BtnMedir.Add_Click({ Start-DeviceMeasure })

$aj.BtnAtajosRestablecer.Add_Click({
    Stop-HotkeyRecording
    foreach ($accion in (Get-HotkeyActions).Keys) {
        $def = (Get-HotkeyActions)[$accion]
        Save-Ajuste $def.Setting $def.Default
    }
    Register-HotkeyMap (Get-HotkeyMap)
    Update-AtajosLista
})

function Set-ActualizarNota {
    param([string]$Texto)
    $aj.ActualizarNota.Text = $Texto
    $aj.ActualizarBloque.Visibility = Get-Visibilidad ([bool]$Texto)
}

function Set-ActualizarNotaAlDia {
    # Las usa el proceso residente, que es un archivo sin tildes.
    param([string]$Version, [switch]$Nueva)
    if ($Nueva) { Set-ActualizarNota ((T 'Listo: Yomika-Voice ya está en la versión {0}.') -f $Version) }
    else { Set-ActualizarNota ((T 'Ya tienes la última versión ({0}).') -f $Version) }
}

$script:actualizacion = $null

# --------------------------------------------------------------------------
# Pronunciacion: el diccionario de fabrica y el del usuario, por idioma y por
# voz (Piper o la voz propia).
# --------------------------------------------------------------------------
$script:dicIdioma = 'es'
$script:dicMotor = 'piper'
$script:dicCargando = $false

function Set-TerminoNota {
    param([string]$Texto)
    Set-FilaAyuda $aj.TerminoFila $Texto
}

function Get-DicRutas {
    if ($script:dicIdioma -eq 'en') { return @{ Base = $paths.TermsFileEn; User = $paths.UserTermsFileEn } }
    return @{ Base = $paths.TermsFile; User = $paths.UserTermsFileEs }
}

function Get-DicGrafia {
    # Como se dice una entrada con la voz que se esta afinando.
    param($Entrada)
    if ($script:dicMotor -eq 'qwen' -and $Entrada.Qwen -ne '') { return $Entrada.Qwen }
    return $Entrada.Piper
}

function Update-DicLista {
    $rutas = Get-DicRutas
    $todas = @(Get-SpeechTermEntries -BasePath $rutas.Base -UserPath $rutas.User)
    $filtro = $aj.DicBuscar.Text.Trim()
    $origenes = @{ 'fabrica' = (T 'fábrica'); 'mio' = (T 'mío'); 'fabrica+mio' = (T 'fábrica, cambiado por ti') }

    $script:dicCargando = $true
    try {
        $aj.DicLista.Items.Clear()
        $mostradas = 0
        foreach ($e in $todas) {
            if ($filtro -ne '' -and $e.Term.IndexOf($filtro, [StringComparison]::OrdinalIgnoreCase) -lt 0 -and
                (Get-DicGrafia $e).IndexOf($filtro, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
            $item = New-Object Windows.Controls.ListBoxItem
            $item.Content = '{0}  →  {1}' -f $e.Term, (Get-DicGrafia $e)
            $item.ToolTip = $origenes[$e.Origin]
            if ($e.Origin -ne 'fabrica') { $item.FontWeight = [Windows.FontWeights]::SemiBold }
            $item.Tag = $e
            [void]$aj.DicLista.Items.Add($item)
            $mostradas++
        }
        $aj.DicConteo.Text = (T '{0} de {1} palabras. En negrita, las que cambiaste tú.') -f $mostradas, $todas.Count
    } finally {
        $script:dicCargando = $false
    }

    $voz = $(if ($script:dicMotor -eq 'qwen') { (T 'la voz propia') } else { 'Piper' })
    $aj.TerminoDiceFila.Header = (T 'Cómo se dice con ') + $voz
    $idiomaClave = $script:dicIdioma
    $motorActual = $engines[$idiomaClave]
    Set-FilaAyuda $aj.DicMotorFila $(if ($script:dicMotor -eq 'qwen' -and $motorActual -ne 'qwen') {
            T 'Ahora este idioma lee con Piper: lo de la voz propia se aplicará cuando la uses.'
        } elseif ($script:dicMotor -eq 'piper' -and $motorActual -eq 'qwen') {
            T 'Ahora este idioma lee con la voz propia: lo de Piper se aplicará cuando lo uses.'
        } else { '' })
}

$aj.DicBuscar.Add_TextChanged({ Update-DicLista })

$aj.DicLista.Add_SelectionChanged({
    if ($script:dicCargando -or $null -eq $aj.DicLista.SelectedItem) { return }
    $e = $aj.DicLista.SelectedItem.Tag
    $aj.TerminoPalabra.Text = $e.Term
    $aj.TerminoDice.Text = Get-DicGrafia $e
    Set-TerminoNota ''
})

$aj.BtnTerminoProbar.Add_Click({
    $texto = $aj.TerminoDice.Text.Trim()
    if ($texto -eq '') { Set-TerminoNota (T 'Escribe cómo se dice para poder probarlo.'); return }
    $lang = 'Spanish'; $frase = (T 'Se dice: ') + $texto + '.'
    if ($script:dicIdioma -eq 'en') { $lang = 'English'; $frase = 'It is pronounced: ' + $texto + '.' }
    $sync.Requests.Enqueue((@{ cmd = 'speak'; lang = $lang; text = $frase; src = 'ajustes' } | ConvertTo-Json -Compress))
    $sync.WakeUi.Invoke()
    Set-TerminoNota ''
})

$aj.BtnTerminoGuardar.Add_Click({
    $rutas = Get-DicRutas
    $palabra = $aj.TerminoPalabra.Text.Trim()
    $texto = $aj.TerminoDice.Text.Trim()
    $actual = Find-SpeechTerm $palabra -Lang $script:dicIdioma

    # Se cambia solo la grafia de la voz elegida: la de la otra se conserva.
    if ($script:dicMotor -eq 'qwen') {
        $piper = $(if ($actual) { $actual.Piper } else { $palabra })
        $qwen = $(if ($texto -eq $piper) { '' } else { $texto })
    } else {
        $piper = $texto
        $qwen = $(if ($actual) { $actual.Qwen } else { '' })
    }
    if (-not (Set-UserSpeechTerm -Path $rutas.User -Term $palabra -Spoken $piper -SpokenQwen $qwen)) {
        Set-TerminoNota (T 'Escribe la palabra y cómo se dice (sin tabuladores).')
        return
    }
    Update-SpeechDictionary
    Update-DicLista
    Set-TerminoNota (T 'Guardado: se aplica desde la próxima lectura.')
})

$aj.BtnTerminoQuitar.Add_Click({
    $rutas = Get-DicRutas
    if (Remove-UserSpeechTerm -Path $rutas.User -Term $aj.TerminoPalabra.Text) {
        Update-SpeechDictionary
        Update-DicLista
        Set-TerminoNota (T 'Quitado: vuelve a sonar como en el diccionario de fábrica (o como viene, si era solo tuya).')
    } else {
        Set-TerminoNota (T 'Esa palabra no tiene una corrección tuya.')
    }
})

$aj.BtnDiagnostico.Add_Click({
    try {
        $log = @(Get-Content -LiteralPath $paths.LogFile -Tail 25 -ErrorAction SilentlyContinue)
        $texto = Get-DiagnosticText -Version (Get-ReadAloudVersion -Root $paths.Root) -Engines $engines `
            -HotkeyReport $script:hotkeyReport -LogTail $log
        [Windows.Clipboard]::SetText($texto)
        Set-ActualizarNota (T 'Diagnóstico copiado: pégalo en la incidencia o en el correo.')
    } catch {
        Set-ActualizarNota ((T 'No se pudo copiar el diagnóstico: ') + $_.Exception.Message)
    }
})

$aj.BtnGitHub.Add_Click({ Start-Process 'https://github.com/DuqueOM/yomika-voice' })

# La guia de uso y la de la voz propia, en GitHub (se ven con sus imagenes;
# en la carpeta de la app tambien estan, en docs\). Reiniciar: lo mismo que
# al cambiar el idioma (1.5.2).
$aj.BtnGuia.Add_Click({ try { Start-Process (Get-DocUrl -Name 'guia.md') } catch { Write-DaemonLog ('No se pudo abrir la guia: {0}' -f $_.Exception.Message) } })
$aj.BtnVozPropia.Add_Click({ try { Start-Process (Get-DocUrl -Name 'voz-personalizada.md') } catch { Write-DaemonLog ('No se pudo abrir la guia de la voz: {0}' -f $_.Exception.Message) } })
$aj.BtnReiniciar.Add_Click({ Restart-Lector -Motivo 'el boton Reiniciar de los ajustes' })

# --------------------------------------------------------------------------
# El archivo para Anki del diccionario del panel (DictionaryAnkiFile): donde
# esta, cambiarlo y abrir su carpeta.
# --------------------------------------------------------------------------
function Update-AnkiRuta {
    Set-FilaAyuda $aj.AnkiFila (Get-AnkiFilePath)
}

$aj.BtnAnkiCambiar.Add_Click({
    $dialogo = New-Object Microsoft.Win32.SaveFileDialog
    $actual = Get-AnkiFilePath
    $dialogo.FileName = Split-Path -Leaf $actual
    $carpeta = Split-Path -Parent $actual
    if ($carpeta -and (Test-Path -LiteralPath $carpeta)) { $dialogo.InitialDirectory = $carpeta }
    $dialogo.Filter = (T 'Archivo CSV') + ' (*.csv)|*.csv'
    $dialogo.DefaultExt = '.csv'
    # "Guardar" agrega filas: elegir un archivo que ya existe no lo borra.
    $dialogo.OverwritePrompt = $false
    $dialogo.Title = T 'Archivo para Anki'
    if ((Invoke-SettingsDialog { $dialogo.ShowDialog($ajustesVentana) }) -eq $true) {
        Save-Ajuste 'DictionaryAnkiFile' $dialogo.FileName
        Update-AnkiRuta
        Write-DaemonLog 'Diccionario: cambiado el archivo para Anki.'
    }
})

$aj.BtnAnkiAbrir.Add_Click({
    $ruta = Get-AnkiFilePath
    try {
        if (Test-Path -LiteralPath $ruta) {
            Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"' + $ruta + '"')
        } else {
            $carpeta = Split-Path -Parent $ruta
            if (-not (Test-Path -LiteralPath $carpeta)) { New-Item -ItemType Directory -Path $carpeta -Force | Out-Null }
            Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $carpeta + '"')
        }
    } catch { Write-DaemonLog ('Diccionario: no se pudo abrir la carpeta de Anki ({0}).' -f $_.Exception.Message) }
})

# --------------------------------------------------------------------------
# "Hecho con": lo de terceros que se instala, con su licencia. Lo del
# diccionario sale del catalogo; el resto, como en NOTICE.
# --------------------------------------------------------------------------
function Update-AcercaCreditos {
    $lineas = New-Object System.Collections.Generic.List[string]
    $lineas.Add((T 'Voz: Piper (MIT, con espeak-ng, GPL-3.0) y sus voces, cada una con su licencia.'))
    $lineas.Add((T 'Traducción: translateLocally (MIT) con los modelos Bergamot de Mozilla (MPL 2.0), y llama.cpp (MIT) con Hy-MT2 de Tencent (Apache 2.0).'))
    foreach ($c in @($script:dictCredits)) { $lineas.Add(((T 'Diccionario: {0}.') -f $c)) }
    Set-FilaAyuda $aj.CreditosFila ($lineas -join "`n")
}

$aj.BtnNotice.Add_Click({
    $notice = Join-Path $paths.Root 'NOTICE'
    try { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $notice + '"') } catch { Write-DaemonLog ('No se pudo abrir NOTICE ({0}).' -f $_.Exception.Message) }
})

function Update-ActualizarFila {
    # "Avisarme cuando haya una version nueva" solo con "Actualizar solo" en
    # No: con Si ya se instala sola (1.5.4).
    $aj.AvisoUpdateFila.Visibility = Get-Visibilidad (-not [bool]$settings.UpdateAuto)
}
Update-ActualizarFila

function Search-Updates {
    # Consulta el ultimo release y deja el resultado en la seccion Acerca de.
    # La usan el boton y el aviso de la bandeja.
    $aj.BtnInstalarUpdate.Visibility = 'Collapsed'
    $script:actualizacion = $null
    $script:actualizacionRelease = $null
    $script:faltaReiniciar = $false
    $aj.BtnInstalarUpdate.Content = T 'Descargar e instalar'
    $ajustesVentana.Cursor = 'Wait'
    Set-ActualizarNota (T 'Consultando GitHub...')
    $ajustesVentana.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Render)
    try {
        $release = Get-LatestRelease
        $actual = Get-ReadAloudVersion -Root $paths.Root
        if (Test-NewerVersion -Current $actual -Latest $release.tag_name) {
            $asset = Select-InstallerAsset $release
            $notas = Get-ReleaseNotesSummary -Body $release.body -MaxLines 10
            if ($null -eq $asset) {
                Set-ActualizarNota ((T 'Hay una versión nueva ({0}), pero todavía no tiene instalador: mira {1}') -f $release.tag_name, $release.html_url)
            } else {
                $script:actualizacion = $asset
                $script:actualizacionRelease = $release
                $mb = [Math]::Round($asset.Size / 1MB, 1)
                Set-ActualizarNota (((T 'Hay una versión nueva: {0} (tú tienes {1}). El instalador pesa {2} MB.') -f $release.tag_name, $actual, $mb) + "`n`n" + $notas)
                $aj.BtnInstalarUpdate.Visibility = 'Visible'
            }
        } elseif ($versionActual -and $versionActual -ne $actual) {
            # "Actualizar solo" ya la bajo, pero sigue abierta la anterior.
            $script:faltaReiniciar = $true
            Set-ActualizarNota ((T 'La versión {0} ya está descargada. Falta reiniciar Yomika-Voice para usarla.') -f $actual)
            $aj.BtnInstalarUpdate.Content = T 'Reiniciar ahora'
            $aj.BtnInstalarUpdate.Visibility = 'Visible'
        } else {
            Set-ActualizarNota ((T 'Ya tienes la última versión ({0}).') -f $actual)
        }
    } catch {
        Set-ActualizarNota (T 'No se pudo consultar GitHub. Revisa tu conexión a internet e inténtalo de nuevo.')
        Write-DaemonLog ('Buscar actualizaciones: ' + $_.Exception.Message)
    } finally {
        $ajustesVentana.Cursor = $null
    }
}

$aj.BtnActualizar.Add_Click({ Search-Updates })


$script:faltaReiniciar = $false
$aj.BtnInstalarUpdate.Add_Click({
    if ($script:faltaReiniciar) {
        Set-ActualizacionPedida
        Restart-Lector -Motivo 'el boton Reiniciar ahora, para usar la version nueva'
        return
    }
    if ($null -eq $script:actualizacion) { return }
    # En una copia de git no se corre el instalador: dejaria una segunda
    # instalacion en otra carpeta (1.5.4). Se pone al dia con git y se
    # reinicia en cuanto esta lista, sin esperar a cerrar los ajustes.
    if ((Get-AutoUpdateKind -Root $paths.Root) -eq 'git') {
        Set-ActualizarNota (T 'Actualizando. Yomika-Voice se reinicia solo en unos segundos.')
        Start-AutoUpdate -Release $script:actualizacionRelease -Manual
        $aj.BtnInstalarUpdate.Visibility = 'Collapsed'
        return
    }
    $respuesta = Invoke-SettingsDialog { [Windows.MessageBox]::Show($ajustesVentana,
        (T 'Se descargará el instalador y se comprobará su suma SHA-256. Después, Yomika-Voice se cerrará, se actualizará y volverá a abrirse solo. ¿Seguir?'),
        'Yomika-Voice', 'YesNo', 'Question') }
    if ($respuesta -ne 'Yes') { return }

    # Sin ventanas, como "Actualizar solo": el instalador vuelve a abrir Read
    # Aloud al terminar. Si asi ya fallo dos veces con esta version, o falta Visual C++, se abre el
    # asistente, que muestra que pasa.
    if (Test-AutoInstallAllowed -State $script:estadoActualizaciones -Version ([string]$script:actualizacionRelease.tag_name) -VcRuntime (Test-VcRuntime)) {
        Set-ActualizarNota (T 'Descargando. Yomika-Voice se cierra, se actualiza y vuelve a abrirse solo en un minuto.')
        $aj.BtnInstalarUpdate.Visibility = 'Collapsed'
        Start-AutoUpdate -Release $script:actualizacionRelease -Manual
        return
    }

    $ajustesVentana.Cursor = 'Wait'
    Set-ActualizarNota (T 'Descargando y verificando el instalador...')
    $ajustesVentana.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Render)
    try {
        $instalador = Save-ReleaseInstaller -Asset $script:actualizacion
        Write-DaemonLog ('Actualizacion: se abre ' + $instalador)
        Start-Process -FilePath $instalador
        Set-ActualizarNota (T 'Instalador abierto. Sigue sus pasos; Yomika-Voice se cerrará.')
    } catch {
        Set-ActualizarNota ((T 'No se pudo actualizar: ') + $_.Exception.Message)
    } finally {
        $ajustesVentana.Cursor = $null
    }
})

$aj.Restablecer.Add_Click({
    $respuesta = Invoke-SettingsDialog { [Windows.MessageBox]::Show($ajustesVentana,
        (T 'Los ajustes del panel vuelven a los de config\settings.psd1 y el lector se reinicia. ¿Seguir?'),
        'Yomika-Voice', 'YesNo', 'Question') }
    if ($respuesta -ne 'Yes') { return }
    Remove-Item -LiteralPath $paths.UserSettingsFile -ErrorAction SilentlyContinue
    Restart-Lector
})

$aj.BtnTradDescargas.Add_Click({ Show-Pagina 'descargas' })
$aj.BtnDicDescargas.Add_Click({ Show-Pagina 'descargas' })
$aj.BtnDescargas.Add_Click({ Show-Pagina 'descargas' })
$aj.BtnMuestra.Add_Click({ Start-VoiceSample })

$ui.BtnSettings.Add_Click({ Invoke-SettingsButton })
Update-SkipLabels
