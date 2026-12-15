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
        Title="Ajustes de Read Aloud"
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
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Cada opcion es una pastilla: se ve de un vistazo cual esta elegida, y
         no hace falta abrir una lista como con un ComboBox, que ademas viene
         claro y desentona sobre el fondo oscuro. -->
    <Style TargetType="RadioButton">
      <Setter Property="Foreground" Value="#D8D8DC"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Margin" Value="0,0,6,6"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="Fondo" Background="#14FFFFFF" BorderBrush="#26FFFFFF" BorderThickness="1"
                    CornerRadius="6" Padding="10,4">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Fondo" Property="BorderBrush" Value="#9AE6B4"/>
              </Trigger>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Fondo" Property="Background" Value="#26FFFFFF"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Fondo" Property="Background" Value="#334ADE80"/>
                <Setter TargetName="Fondo" Property="BorderBrush" Value="#8C4ADE80"/>
                <Setter Property="Foreground" Value="#C6F6D5"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.4"/>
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
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Margin" Value="0,16,0,4"/>
    </Style>
    <Style x:Key="Etiqueta" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#E6E6EA"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Margin" Value="0,8,0,5"/>
    </Style>
    <Style x:Key="Valor" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#C8C8CC"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="TextAlignment" Value="Right"/>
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
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="Margin" Value="0,0,0,2"/>
    </Style>
  </Window.Resources>

  <Border Background="#F71B1B1F" BorderBrush="#33FFFFFF" BorderThickness="1" CornerRadius="10"
          Padding="16,10,8,14" Width="420" Margin="12">
    <Border.Effect>
      <DropShadowEffect BlurRadius="16" ShadowDepth="2" Opacity="0.5" Color="#000000"/>
    </Border.Effect>
    <StackPanel>
      <Grid x:Name="Titulo" Background="Transparent" Margin="0,0,8,0" Cursor="SizeAll">
        <TextBlock Text="Ajustes" Foreground="#E6E6EA" FontFamily="Segoe UI" FontSize="15"
                   FontWeight="SemiBold" VerticalAlignment="Center"/>
        <Button x:Name="Cerrar" Content="&#xE711;" FontFamily="Segoe MDL2 Assets" FontSize="11"
                Width="26" Height="26" HorizontalAlignment="Right" Foreground="#C8C8CC" ToolTip="Cerrar"/>
      </Grid>

      <ScrollViewer x:Name="Scroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <StackPanel Margin="0,0,10,0">

          <TextBlock Style="{StaticResource Seccion}" Text="APARIENCIA"/>

          <TextBlock Style="{StaticResource Etiqueta}" Text="Idioma de la aplicación"/>
          <WrapPanel>
            <RadioButton GroupName="IdiomaUI" Tag="auto" Content="Automático"/>
            <RadioButton GroupName="IdiomaUI" Tag="es" Content="Español (ES)"/>
            <RadioButton GroupName="IdiomaUI" Tag="en" Content="English (EN)"/>
          </WrapPanel>
          <TextBlock Style="{StaticResource Nota}" Text="El lector se reinicia para cambiar el idioma."/>
          <TextBlock Style="{StaticResource Etiqueta}" Text="Tema"/>
          <WrapPanel>
            <RadioButton GroupName="Tema" Tag="system" Content="Como Windows"/>
            <RadioButton GroupName="Tema" Tag="dark" Content="Oscuro"/>
            <RadioButton GroupName="Tema" Tag="light" Content="Claro"/>
          </WrapPanel>
          <TextBlock Style="{StaticResource Etiqueta}" Text="Color de acento"/>
          <WrapPanel>
            <RadioButton GroupName="Acento" Tag="green" Content="Verde"/>
            <RadioButton GroupName="Acento" Tag="blue" Content="Azul"/>
            <RadioButton GroupName="Acento" Tag="purple" Content="Violeta"/>
            <RadioButton GroupName="Acento" Tag="pink" Content="Rosa"/>
            <RadioButton GroupName="Acento" Tag="orange" Content="Naranja"/>
            <RadioButton GroupName="Acento" Tag="red" Content="Rojo"/>
            <RadioButton GroupName="Acento" Tag="teal" Content="Turquesa"/>
            <RadioButton GroupName="Acento" Tag="yellow" Content="Amarillo"/>
          </WrapPanel>
          <TextBlock Style="{StaticResource Nota}" Text="Se aplican al instante."/>

          <Grid>
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="150"/><ColumnDefinition Width="*"/><ColumnDefinition Width="56"/>
            </Grid.ColumnDefinitions>
            <TextBlock Style="{StaticResource Etiqueta}" Text="Opacidad en reposo"/>
            <Slider x:Name="Opacidad" AutomationProperties.Name="Opacidad en reposo" Grid.Column="1" Minimum="0.3" Maximum="1" TickFrequency="0.05"
                    LargeChange="0.1" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center"/>
            <TextBlock x:Name="OpacidadValor" Grid.Column="2" Style="{StaticResource Valor}"/>
          </Grid>
          <TextBlock Style="{StaticResource Nota}"
                     Text="Al hacer clic sobre el reproductor se vuelve opaco del todo."/>

          <TextBlock Style="{StaticResource Etiqueta}" Text="Tamaño del reproductor"/>
          <WrapPanel>
            <RadioButton GroupName="Escala" Tag="0.9" Content="90 %"/>
            <RadioButton GroupName="Escala" Tag="1" Content="100 %"/>
            <RadioButton GroupName="Escala" Tag="1.15" Content="115 %"/>
            <RadioButton GroupName="Escala" Tag="1.3" Content="130 %"/>
            <RadioButton GroupName="Escala" Tag="1.5" Content="150 %"/>
          </WrapPanel>

          <Grid>
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="150"/><ColumnDefinition Width="*"/><ColumnDefinition Width="56"/>
            </Grid.ColumnDefinitions>
            <TextBlock Style="{StaticResource Etiqueta}" Text="Letra del texto"/>
            <Slider x:Name="Fuente" AutomationProperties.Name="Letra del texto" Grid.Column="1" Minimum="10" Maximum="22" TickFrequency="1"
                    LargeChange="2" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center"/>
            <TextBlock x:Name="FuenteValor" Grid.Column="2" Style="{StaticResource Valor}"/>
          </Grid>

          <TextBlock Style="{StaticResource Etiqueta}" Text="Panel de texto al aparecer"/>
          <WrapPanel>
            <RadioButton GroupName="Panel" Tag="recordar" Content="Como lo dejé"/>
            <RadioButton GroupName="Panel" Tag="abierto" Content="Abierto"/>
            <RadioButton GroupName="Panel" Tag="cerrado" Content="Cerrado"/>
          </WrapPanel>
          <TextBlock Style="{StaticResource Etiqueta}" Text="Resaltar la palabra que se lee"/>
          <WrapPanel>
            <RadioButton GroupName="Palabra" Tag="True" Content="Sí"/>
            <RadioButton GroupName="Palabra" Tag="False" Content="No"/>
          </WrapPanel>
          <TextBlock Style="{StaticResource Nota}" Text="Se calcula por lo que dura el audio: puede ir una palabra por delante o por detrás."/>

          <Grid>
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="150"/><ColumnDefinition Width="*"/><ColumnDefinition Width="56"/>
            </Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
            <TextBlock Style="{StaticResource Etiqueta}" Text="Alto del panel"/>
            <Slider x:Name="PanelAlto" AutomationProperties.Name="Alto del panel" Grid.Column="1" Minimum="80" Maximum="700" TickFrequency="10"
                    LargeChange="50" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center"/>
            <TextBlock x:Name="PanelAltoValor" Grid.Column="2" Style="{StaticResource Valor}"/>
            <TextBlock Grid.Row="1" Style="{StaticResource Etiqueta}" Text="Ancho del reproductor"/>
            <Slider x:Name="PanelAncho" AutomationProperties.Name="Ancho del reproductor" Grid.Row="1" Grid.Column="1" Maximum="1400" TickFrequency="10"
                    LargeChange="100" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center"/>
            <TextBlock x:Name="PanelAnchoValor" Grid.Row="1" Grid.Column="2" Style="{StaticResource Valor}"/>
          </Grid>
          <TextBlock Style="{StaticResource Nota}" Text="También se cambia arrastrando los bordes del reproductor."/>

          <!-- Las opciones tecnicas (1.5.2): la voz propia, la tarjeta grafica y
               el modelo del traductor. Ocultas por defecto, para que el panel
               sea facil de usar; Update-Avanzadas las muestra. -->
          <TextBlock Style="{StaticResource Etiqueta}" Text="Mostrar las opciones avanzadas"/>
          <WrapPanel>
            <RadioButton GroupName="Avanzadas" Tag="True" Content="Sí"/>
            <RadioButton GroupName="Avanzadas" Tag="False" Content="No"/>
          </WrapPanel>
          <TextBlock Style="{StaticResource Nota}" Text="Las técnicas: el rendimiento de la voz de Qwen3-TTS, la tarjeta gráfica y el modelo del traductor. Sin ellas, Read Aloud elige solo lo mejor para este equipo."/>

          <TextBlock Style="{StaticResource Seccion}" Text="IDIOMAS Y VOCES"/>
          <TextBlock Style="{StaticResource Nota}" Text="Cada idioma lee con una voz. Básica (Piper): en cualquier equipo. Alta calidad (Qwen3-TTS sin entrenar): con tarjeta NVIDIA de 8 GB. Tus voces: las que entrenas en Crea tu propia voz."/>
          <!-- Los idiomas (ADR 0018): "Agregar idioma" muestra los que faltan;
               debajo, cada idioma instalado con sus voces por calidad
               (Update-IdiomasVoces). -->
          <Button x:Name="BtnAgregarIdioma" Content="+ Agregar idioma" Padding="12,5" Margin="0,8,0,0"
                  HorizontalAlignment="Left" Background="#14FFFFFF"/>
          <StackPanel x:Name="IdiomasNuevos" Visibility="Collapsed" Margin="0,4,0,0"/>
          <TextBlock x:Name="IdiomasNota" Style="{StaticResource Nota}" Visibility="Collapsed"/>
          <StackPanel x:Name="IdiomasFilas"/>
          <!-- Voces de la persona: una que bajo (archivo) o una creada desde
               una grabacion, con nuestro modelo o con otro Qwen3-TTS Base. -->
          <TextBlock Style="{StaticResource Etiqueta}" Text="Más voces, para cualquier idioma" FontWeight="Bold" Margin="0,16,0,4"/>
          <WrapPanel>
            <Button x:Name="BtnAgregarVoz" Content="Agregar una voz desde un archivo" Padding="12,5" Margin="0,0,6,6"
                    Background="#14FFFFFF"/>
            <Button x:Name="BtnCrearVoz" Content="Crear una voz desde una grabación" Padding="12,5" Margin="0,0,6,6"
                    Background="#14FFFFFF"/>
          </WrapPanel>
          <TextBlock Style="{StaticResource Nota}" Text="Puedes agregar una voz de Piper (.onnx) o de Qwen3-TTS (ajuste.json) que hayas bajado. Solo se aceptan archivos de datos, que no ejecutan código."/>
          <StackPanel x:Name="CrearVozForm" Visibility="Collapsed" Margin="0,8,0,0">
            <TextBlock Style="{StaticResource Nota}" Text="Graba de 10 a 30 segundos de una sola persona, sin música ni ruido. La voz imita su timbre; no hay que entrenar nada."/>
            <Button x:Name="BtnVozGrabacion" Content="Elegir la grabación" Padding="12,3" Margin="0,4,0,0"
                    HorizontalAlignment="Left" Background="#14FFFFFF"/>
            <TextBlock x:Name="VozGrabacionNombre" Style="{StaticResource Nota}" Visibility="Collapsed"/>
            <TextBlock Style="{StaticResource Etiqueta}" Text="Nombre de la voz"/>
            <TextBox x:Name="VozNombre" Style="{StaticResource Campo}" MaxLength="40"
                     AutomationProperties.Name="Nombre de la voz"/>
            <TextBlock Style="{StaticResource Etiqueta}" Text="Idioma de la grabación"/>
            <WrapPanel x:Name="VozIdiomas"/>
            <TextBlock Style="{StaticResource Etiqueta}" Text="Modelo"/>
            <WrapPanel>
              <RadioButton x:Name="VozModeloNuestro" GroupName="VozModelo" Content="Qwen3-TTS de Read Aloud" IsChecked="True"/>
              <RadioButton x:Name="VozModeloOtro" GroupName="VozModelo" Content="Otro que descargué"/>
            </WrapPanel>
            <StackPanel x:Name="VozModeloFila" Visibility="Collapsed">
              <TextBlock Style="{StaticResource Nota}" Text="Sirve un Qwen3-TTS Base en formato .safetensors: elige el config.json de su carpeta. En la tarjeta cabe un modelo: las voces de otro se leen con Piper."/>
              <Button x:Name="BtnVozModelo" Content="Elegir el config.json del modelo" Padding="12,3" Margin="0,4,0,0"
                      HorizontalAlignment="Left" Background="#14FFFFFF"/>
              <TextBlock x:Name="VozModeloNota" Style="{StaticResource Nota}" Visibility="Collapsed"/>
            </StackPanel>
            <CheckBox x:Name="VozPermiso" Content="Es mi voz, o tengo permiso para usarla" Foreground="#E6E6EA"
                      Margin="0,8,0,0"/>
            <Button x:Name="BtnVozCrear" Content="Crear la voz" Padding="12,5" Margin="0,8,0,0" IsEnabled="False"
                    HorizontalAlignment="Left" Background="#14FFFFFF"/>
          </StackPanel>
          <TextBlock x:Name="MotorNota" Style="{StaticResource Nota}" Margin="0,8,0,0"/>
          <TextBlock Style="{StaticResource Etiqueta}" Text="Idioma principal (traducción y diccionario)"/>
          <WrapPanel x:Name="Principales">
            <RadioButton GroupName="Principal" Tag="auto" Content="Como la aplicación"/>
            <RadioButton GroupName="Principal" Tag="es" Content="Español (ES)"/>
            <RadioButton GroupName="Principal" Tag="en" Content="English (EN)"/>
          </WrapPanel>
          <!-- Con solo espanol e ingles el segundo es el otro de los dos. -->
          <StackPanel x:Name="SegundoFila" Visibility="Collapsed">
            <TextBlock Style="{StaticResource Etiqueta}" Text="Segundo idioma (si el texto ya está en el principal)"/>
            <WrapPanel x:Name="Segundos">
              <RadioButton GroupName="Segundo" Tag="auto" Content="Automático"/>
              <RadioButton GroupName="Segundo" Tag="es" Content="Español (ES)"/>
              <RadioButton GroupName="Segundo" Tag="en" Content="English (EN)"/>
            </WrapPanel>
          </StackPanel>
          <!-- Crea tu propia voz (1.5.2): la guia para desarrolladores, de
               entrenarla a dejarla leyendo aqui (docs\voz-personalizada.md). -->
          <TextBlock Style="{StaticResource Nota}" Margin="0,6,0,0"
                     Text="¿Quieres leer con tu propia voz? La guía explica cómo entrenarla con Qwen3-TTS y dejarla leyendo en Read Aloud. Aparece en Tus voces de cada idioma. Necesita una tarjeta NVIDIA de 8 GB y algo de práctica con la consola."/>
          <Button x:Name="BtnVozPropia" Content="Crea tu propia voz" Padding="12,5" Margin="0,6,0,0"
                  HorizontalAlignment="Left" Background="#14FFFFFF"
                  ToolTip="Abre la guía para desarrolladores en GitHub"/>
          <!-- Una voz que en este equipo tarda mas que su audio
               (runtime\voces_equipo.json, de la instalacion o de Medir este
               equipo): la lectura espera entre frases. -->
          <StackPanel x:Name="VozLentaFila" Visibility="Collapsed" Margin="0,6,0,0">
            <TextBlock x:Name="VozLentaNota" Style="{StaticResource Nota}" Foreground="#E6E6EA"/>
            <Button x:Name="BtnVozRapida" Content="Usar la voz más rápida" Padding="12,5" Margin="0,6,0,0"
                    HorizontalAlignment="Left" Background="#14FFFFFF"/>
          </StackPanel>

          <StackPanel x:Name="AvanzadoVoz">
            <TextBlock Style="{StaticResource Etiqueta}" Text="Rendimiento"/>
            <WrapPanel>
              <RadioButton GroupName="Rendimiento" Tag="rapido" Content="Rápido"/>
              <RadioButton GroupName="Rendimiento" Tag="ahorro" Content="Ahorro de recursos"/>
            </WrapPanel>
            <TextBlock x:Name="RendimientoNota" Style="{StaticResource Nota}"/>
            <TextBlock Style="{StaticResource Etiqueta}" Text="Si la voz de Qwen3-TTS aún está cargando"/>
            <WrapPanel>
              <RadioButton GroupName="EsperaQwen" Tag="6" Content="Leer con Piper mientras tanto"/>
              <RadioButton GroupName="EsperaQwen" Tag="120" Content="Esperar a esa voz"/>
            </WrapPanel>
            <TextBlock Style="{StaticResource Nota}" Text="Cargar la voz de Qwen3-TTS tarda de 15 a 50 s al abrir Read Aloud. Con Piper mientras tanto, la lectura empieza enseguida pero las primeras frases suenan con otra voz."/>
            <StackPanel x:Name="MinutosFila">
              <TextBlock Style="{StaticResource Etiqueta}" Text="Liberar la voz tras este tiempo sin leer"/>
              <WrapPanel>
                <RadioButton GroupName="Minutos" Tag="2" Content="2 min"/>
                <RadioButton GroupName="Minutos" Tag="5" Content="5 min"/>
                <RadioButton GroupName="Minutos" Tag="10" Content="10 min"/>
                <RadioButton GroupName="Minutos" Tag="30" Content="30 min"/>
              </WrapPanel>
            </StackPanel>
          </StackPanel>

          <TextBlock Style="{StaticResource Seccion}" Text="LECTURA"/>

          <TextBlock Style="{StaticResource Etiqueta}" Text="Cerrar el reproductor al terminar una lectura"/>
          <WrapPanel>
            <RadioButton GroupName="Cerrar" Tag="True" Content="Sí"/>
            <RadioButton GroupName="Cerrar" Tag="False" Content="No"/>
          </WrapPanel>
          <TextBlock Style="{StaticResource Etiqueta}" Text="Cerrar el reproductor al terminar una traducción"/>
          <WrapPanel>
            <RadioButton GroupName="CerrarTrad" Tag="True" Content="Sí"/>
            <RadioButton GroupName="CerrarTrad" Tag="False" Content="No"/>
          </WrapPanel>
          <TextBlock Style="{StaticResource Nota}" Text="También se cambia con el alfiler del reproductor, para el modo que se está viendo: lectura o traducción."/>

          <TextBlock Style="{StaticResource Etiqueta}" Text="Salto de los botones de retroceder y avanzar"/>
          <WrapPanel>
            <RadioButton GroupName="Salto" Tag="5" Content="5 s"/>
            <RadioButton GroupName="Salto" Tag="10" Content="10 s"/>
            <RadioButton GroupName="Salto" Tag="15" Content="15 s"/>
            <RadioButton GroupName="Salto" Tag="30" Content="30 s"/>
          </WrapPanel>

          <TextBlock Style="{StaticResource Etiqueta}" Text="Idioma si el texto es corto o ambiguo"/>
          <WrapPanel>
            <RadioButton GroupName="Idioma" Tag="es" Content="Español"/>
            <RadioButton GroupName="Idioma" Tag="en" Content="Inglés"/>
          </WrapPanel>

          <Grid Margin="0,4,0,0">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="150"/><ColumnDefinition Width="*"/><ColumnDefinition Width="56"/>
            </Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
            <TextBlock Style="{StaticResource Etiqueta}" Text="Pausa entre frases"/>
            <Slider x:Name="PausaFrase" AutomationProperties.Name="Pausa entre frases" Grid.Column="1" Minimum="0" Maximum="1" TickFrequency="0.02"
                    LargeChange="0.1" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center"/>
            <TextBlock x:Name="PausaFraseValor" Grid.Column="2" Style="{StaticResource Valor}"/>
            <TextBlock Grid.Row="1" Style="{StaticResource Etiqueta}" Text="Pausa entre párrafos"/>
            <Slider x:Name="PausaParrafo" AutomationProperties.Name="Pausa entre párrafos" Grid.Row="1" Grid.Column="1" Minimum="0" Maximum="1.5"
                    TickFrequency="0.05" LargeChange="0.15" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center"/>
            <TextBlock x:Name="PausaParrafoValor" Grid.Row="1" Grid.Column="2" Style="{StaticResource Valor}"/>
          </Grid>
          <TextBlock Style="{StaticResource Nota}"
                     Text="Los cambios de pausa se notan desde la próxima lectura."/>

          <TextBlock Style="{StaticResource Seccion}" Text="TRADUCCIÓN"/>
          <TextBlock x:Name="TraduccionNota" Style="{StaticResource Nota}"/>
          <StackPanel x:Name="TraduccionOpciones">
            <TextBlock Style="{StaticResource Etiqueta}" Text="Traducción rápida"/>
            <WrapPanel>
              <RadioButton GroupName="Traducir" Tag="True" Content="Sí"/>
              <RadioButton GroupName="Traducir" Tag="False" Content="No"/>
            </WrapPanel>
            <StackPanel x:Name="TraduccionDetalle">
              <StackPanel x:Name="TradCalidadFila">
                <TextBlock Style="{StaticResource Etiqueta}" Text="Calidad de la traducción"/>
                <WrapPanel>
                  <RadioButton GroupName="TradCalidad" Tag="auto" Content="Automática"
                               ToolTip="La mejor que cabe en el equipo en ese momento"/>
                  <RadioButton x:Name="TradBasica" GroupName="TradCalidad" Tag="basic" Content="Básica"/>
                  <RadioButton x:Name="TradAlta" GroupName="TradCalidad" Tag="high" Content="Alta"/>
                </WrapPanel>
                <TextBlock Style="{StaticResource Nota}" Text="Básica traduce al instante y literal; Alta usa un modelo de lenguaje, más natural, que tarda uno o dos segundos más."/>
              </StackPanel>
              <StackPanel x:Name="AvanzadoTradTarjeta">
              <StackPanel x:Name="TradPrioridadFila">
                <TextBlock Style="{StaticResource Etiqueta}" Text="Prioridad de la tarjeta gráfica"/>
                <WrapPanel>
                  <RadioButton GroupName="TradPrioridad" Tag="auto" Content="Automática"/>
                  <RadioButton GroupName="TradPrioridad" Tag="voice" Content="Voz propia"/>
                  <RadioButton GroupName="TradPrioridad" Tag="translation" Content="Traductor"/>
                </WrapPanel>
                <TextBlock Style="{StaticResource Nota}" Text="La voz propia y el mejor traductor no caben juntos en la tarjeta. Con Voz propia se traduce con lo que quepa a su lado; con Traductor la voz propia cede la tarjeta y se lee con Piper; Automática elige lo más equilibrado."/>
                <TextBlock Style="{StaticResource Etiqueta}" Text="Volver sola a la voz propia"/>
                <WrapPanel>
                  <RadioButton GroupName="TradVuelta" Tag="True" Content="Sí"/>
                  <RadioButton GroupName="TradVuelta" Tag="False" Content="No"/>
                </WrapPanel>
                <StackPanel x:Name="TradMinutosFila">
                  <TextBlock Style="{StaticResource Etiqueta}" Text="Tras este tiempo sin traducir"/>
                  <WrapPanel>
                    <RadioButton GroupName="TradMinutos" Tag="5" Content="5 min"/>
                    <RadioButton GroupName="TradMinutos" Tag="10" Content="10 min"/>
                    <RadioButton GroupName="TradMinutos" Tag="15" Content="15 min"/>
                    <RadioButton GroupName="TradMinutos" Tag="30" Content="30 min"/>
                  </WrapPanel>
                </StackPanel>
                <TextBlock Style="{StaticResource Nota}" Text="Nunca vuelve a mitad de una lectura. También se vuelve a mano desde el reproductor o la bandeja."/>
              </StackPanel>
              </StackPanel>
              <TextBlock Style="{StaticResource Etiqueta}" Text="Modo subtítulos"/>
              <WrapPanel>
                <RadioButton GroupName="TradPractica" Tag="True" Content="Sí"/>
                <RadioButton GroupName="TradPractica" Tag="False" Content="No"/>
              </WrapPanel>
              <TextBlock Style="{StaticResource Nota}" Text="Lee el original con la voz de su idioma y pone la traducción debajo de cada frase. También se cambia con el botón de subtítulos del reproductor."/>
              <!-- La marca del texto pequeno (1.5.3): TranslateMarkOther. -->
              <TextBlock Style="{StaticResource Etiqueta}" Text="Marcar en la otra versión lo que se lee"/>
              <WrapPanel>
                <RadioButton GroupName="TradMarca" Tag="auto" Content="Automático"/>
                <RadioButton GroupName="TradMarca" Tag="always" Content="Siempre"/>
                <RadioButton GroupName="TradMarca" Tag="never" Content="Nunca"/>
              </WrapPanel>
              <TextBlock Style="{StaticResource Nota}" Text="El texto pequeño (el original, o la traducción en el modo subtítulos) se marca con el color de acento, y así se distingue cada idioma de un vistazo. Siempre: las frases cortas enteras y, en las largas, la parte que va sonando, más o menos. Automático: solo las frases largas y los trozos que no se pudieron separar."/>
              <StackPanel x:Name="DicPanelFila" Visibility="Collapsed">
                <TextBlock Style="{StaticResource Etiqueta}" Text="Diccionario en el panel"/>
                <WrapPanel>
                  <RadioButton GroupName="DicPanel" Tag="True" Content="Sí"/>
                  <RadioButton GroupName="DicPanel" Tag="False" Content="No"/>
                </WrapPanel>
                <TextBlock Style="{StaticResource Nota}" Text="Ctrl+clic en una palabra del panel, o clic derecho y «Buscar» (también con 2 a 6 palabras seleccionadas, como «give up»). «Guardar» la agrega a un archivo CSV para importarla en Anki."/>
                <TextBlock Style="{StaticResource Etiqueta}" Text="Archivo para Anki"/>
                <TextBlock x:Name="AnkiRuta" Style="{StaticResource Nota}"/>
                <WrapPanel Margin="0,4,0,0">
                  <Button x:Name="BtnAnkiCambiar" Content="Cambiar..." Padding="12,5" Margin="0,0,6,6" Background="#14FFFFFF"/>
                  <Button x:Name="BtnAnkiAbrir" Content="Abrir la carpeta" Padding="12,5" Margin="0,0,6,6" Background="#14FFFFFF"/>
                </WrapPanel>
              </StackPanel>
              <StackPanel x:Name="AvanzadoTradModelo">
              <StackPanel x:Name="TradModeloFila">
                <TextBlock Style="{StaticResource Etiqueta}" Text="Avanzado: modelo"/>
                <WrapPanel x:Name="TradModelos">
                  <RadioButton GroupName="TradModelo" Tag="" Content="Automático"/>
                </WrapPanel>
              </StackPanel>
              <StackPanel x:Name="TradDondeFila">
                <TextBlock Style="{StaticResource Etiqueta}" Text="Avanzado: dónde corre el modelo"/>
                <WrapPanel>
                  <RadioButton GroupName="TradDonde" Tag="auto" Content="Automático"/>
                  <RadioButton x:Name="TradDondeGpu" GroupName="TradDonde" Tag="gpu" Content="Tarjeta gráfica"/>
                  <RadioButton GroupName="TradDonde" Tag="cpu" Content="Procesador"/>
                </WrapPanel>
              </StackPanel>
              <TextBlock Style="{StaticResource Etiqueta}" Text="Medir este equipo"/>
              <TextBlock Style="{StaticResource Nota}" Text="Prueba de uno o dos minutos que mide cuánto tardan las voces de Piper frente a lo que dura su audio, y cada traductor que cabe en este equipo, para que Automática elija mejor. Usa el procesador y la tarjeta mientras tanto."/>
              <Button x:Name="BtnMedir" Content="Medir este equipo" Padding="12,5" Margin="0,6,0,0" HorizontalAlignment="Left" Background="#14FFFFFF"/>
              <TextBlock x:Name="MedirNota" Style="{StaticResource Nota}"/>
              </StackPanel>
            </StackPanel>
          </StackPanel>

          <TextBlock Style="{StaticResource Seccion}" Text="PRONUNCIACIÓN"/>
          <TextBlock Style="{StaticResource Nota}"
                     Text="Aquí está todo lo que cambia cómo suenan las palabras: el diccionario de fábrica y tus correcciones. Elige el idioma del texto y la voz que quieres afinar, busca la palabra (o escribe una nueva), cámbiala y pulsa Probar. Guardar la aplica a la lectura siguiente."/>
          <TextBlock Style="{StaticResource Etiqueta}" Text="Idioma del texto"/>
          <WrapPanel>
            <RadioButton GroupName="DicIdioma" Tag="es" Content="Español"/>
            <RadioButton GroupName="DicIdioma" Tag="en" Content="Inglés"/>
          </WrapPanel>
          <TextBlock Style="{StaticResource Etiqueta}" Text="Voz que se afina"/>
          <WrapPanel>
            <RadioButton GroupName="DicMotor" Tag="piper" Content="Piper"/>
            <RadioButton GroupName="DicMotor" Tag="qwen" Content="Voz propia"/>
          </WrapPanel>
          <TextBlock x:Name="DicMotorNota" Style="{StaticResource Nota}"/>
          <TextBlock Style="{StaticResource Etiqueta}" Text="Buscar"/>
          <TextBox x:Name="DicBuscar" AutomationProperties.Name="Buscar" Style="{StaticResource Campo}"/>
          <ListBox x:Name="DicLista" AutomationProperties.Name="Palabras del diccionario" Style="{StaticResource Lista}" Margin="0,4,0,0"/>
          <TextBlock x:Name="DicConteo" Style="{StaticResource Nota}" Margin="0,2,0,0"/>
          <TextBlock Style="{StaticResource Etiqueta}" Text="Palabra"/>
          <TextBox x:Name="TerminoPalabra" AutomationProperties.Name="Palabra" Style="{StaticResource Campo}"/>
          <TextBlock x:Name="TerminoDiceEtiqueta" Style="{StaticResource Etiqueta}" Text="Cómo se dice"/>
          <TextBox x:Name="TerminoDice" AutomationProperties.Name="Cómo se dice" Style="{StaticResource Campo}"/>
          <WrapPanel Margin="0,8,0,0">
            <Button x:Name="BtnTerminoProbar" Content="Probar" Padding="12,5" Margin="0,0,6,6" Background="#14FFFFFF"/>
            <Button x:Name="BtnTerminoGuardar" Content="Guardar" Padding="12,5" Margin="0,0,6,6" Background="#333B82F6"/>
            <Button x:Name="BtnTerminoQuitar" Content="Quitar el mío" Padding="12,5" Margin="0,0,6,6" Background="#14FFFFFF"
                    ToolTip="Quita tu corrección y vuelve a la del diccionario de fábrica; si la palabra era solo tuya, la borra"/>
          </WrapPanel>
          <TextBlock x:Name="TerminoNota" Style="{StaticResource Nota}" Visibility="Collapsed"/>

          <TextBlock Style="{StaticResource Seccion}" Text="ATAJOS DE TECLADO"/>
          <StackPanel x:Name="AtajosFilas" Margin="0,2,0,4"/>
          <TextBlock Style="{StaticResource Nota}"
                     Text="Haz clic en un atajo y pulsa la combinación nueva (Esc cancela, Supr lo desactiva). Se aplica al momento."/>
          <TextBlock x:Name="AtajosAviso" Style="{StaticResource Nota}" Foreground="#F6C177"
                     Visibility="Collapsed" Margin="0,4,0,0"/>
          <Button x:Name="BtnAtajosRestablecer" Content="Restablecer atajos" Padding="12,5" Margin="0,6,0,0"
                  HorizontalAlignment="Left" Background="#14FFFFFF" ToolTip="Vuelve a los atajos de fábrica"/>

          <TextBlock Style="{StaticResource Seccion}" Text="ACERCA DE"/>
          <TextBlock x:Name="AcercaVersion" Style="{StaticResource Etiqueta}" Margin="0,2,0,4"/>
          <TextBlock Style="{StaticResource Nota}"
                     Text="Gratis y de código abierto. ¿Encontraste un error o tienes una idea? Abre una incidencia en GitHub o escribe a duqueortegamutis@gmail.com."/>
          <!-- Las fuentes de terceros que se instalan, con su licencia: las del
               diccionario salen del catalogo (config\idiomas.psd1). -->
          <TextBlock Style="{StaticResource Etiqueta}" Text="Hecho con"/>
          <TextBlock x:Name="AcercaCreditos" Style="{StaticResource Nota}"/>
          <Button x:Name="BtnNotice" Content="Ver todas las licencias (NOTICE)" Padding="12,5" Margin="0,4,0,0"
                  HorizontalAlignment="Left" Background="#14FFFFFF"/>
          <!-- Actualizar solo (1.5.4): UpdateAuto. Con No, el aviso de antes
               (UpdateCheck); Update-ActualizarFila lo muestra u oculta. -->
          <TextBlock Style="{StaticResource Etiqueta}" Text="Actualizar solo"/>
          <WrapPanel>
            <RadioButton GroupName="ActualizarSolo" Tag="True" Content="Sí"/>
            <RadioButton GroupName="ActualizarSolo" Tag="False" Content="No"/>
          </WrapPanel>
          <TextBlock Style="{StaticResource Nota}" Text="Al abrir Read Aloud (y una vez al día) busca una versión nueva en GitHub; si la hay, la baja, comprueba su suma SHA-256 y la instala cuando no estás leyendo: Read Aloud se cierra y vuelve a abrirse solo. Tus ajustes se conservan y no se envía ningún dato tuyo."/>
          <StackPanel x:Name="AvisoUpdateFila">
            <TextBlock Style="{StaticResource Etiqueta}" Text="Avisarme cuando haya una versión nueva"/>
            <WrapPanel>
              <RadioButton GroupName="AvisoUpdate" Tag="True" Content="Sí"/>
              <RadioButton GroupName="AvisoUpdate" Tag="False" Content="No"/>
            </WrapPanel>
            <TextBlock Style="{StaticResource Nota}" Text="Una consulta a GitHub al día; solo muestra un aviso, no instala nada sin que lo confirmes y no envía ningún dato tuyo."/>
          </StackPanel>
          <WrapPanel Margin="0,8,0,0">
            <Button x:Name="BtnDiagnostico" Content="Copiar diagnóstico" Padding="12,5" Margin="0,0,6,6"
                    Background="#14FFFFFF"
                    ToolTip="Copia un resumen (versión, motores, atajos y registro) para pegarlo en una incidencia"/>
            <Button x:Name="BtnActualizar" Content="Buscar actualizaciones" Padding="12,5" Margin="0,0,6,6"
                    Background="#14FFFFFF"
                    ToolTip="Consulta GitHub solo ahora; Read Aloud no consulta nada por su cuenta"/>
            <Button x:Name="BtnGitHub" Content="Abrir GitHub" Padding="12,5" Margin="0,0,6,6"
                    Background="#14FFFFFF"/>
            <Button x:Name="BtnGuia" Content="Guía de uso" Padding="12,5" Margin="0,0,6,6"
                    Background="#14FFFFFF" ToolTip="Cómo se usa Read Aloud, paso a paso (en GitHub)"/>
            <Button x:Name="BtnReiniciar" Content="Reiniciar Read Aloud" Padding="12,5" Margin="0,0,6,6"
                    Background="#14FFFFFF"
                    ToolTip="Cierra y vuelve a abrir Read Aloud, con la versión instalada. Sirve si algo se traba."/>
          </WrapPanel>
          <TextBlock x:Name="ActualizarNota" Style="{StaticResource Nota}" Visibility="Collapsed"/>
          <Button x:Name="BtnInstalarUpdate" Content="Descargar e instalar" Padding="12,5" Margin="0,6,0,0"
                  HorizontalAlignment="Left" Background="#333B82F6" Visibility="Collapsed"/>
        </StackPanel>
      </ScrollViewer>

      <Grid Margin="0,14,8,0">
        <Button x:Name="Restablecer" Content="Restablecer todo" Padding="12,5" HorizontalAlignment="Left"
                Background="#14FFFFFF" ToolTip="Vuelve a los valores de config\settings.psd1"/>
        <TextBlock Style="{StaticResource Nota}" Text="Los cambios se guardan solos." HorizontalAlignment="Right"
                   VerticalAlignment="Center" Margin="0"/>
      </Grid>
    </StackPanel>
  </Border>
</Window>
'@

$xamlAjustes = ConvertTo-DynamicXaml -Xaml (Add-AutomationNames (Convert-XamlLanguage $xamlAjustes))
$ajustesVentana = [Windows.Markup.XamlReader]::Load([Xml.XmlReader]::Create((New-Object IO.StringReader($xamlAjustes))))
Set-ThemeResources -Resources $ajustesVentana.Resources -Palette $script:paleta
$aj = @{}
foreach ($nombre in @('Titulo', 'Cerrar', 'Scroll', 'Opacidad', 'OpacidadValor', 'Fuente', 'FuenteValor',
                      'PanelAlto', 'PanelAltoValor', 'PanelAncho', 'PanelAnchoValor', 'MotorNota',
                      'BtnAgregarIdioma', 'IdiomasNuevos', 'Principales', 'SegundoFila', 'Segundos', 'IdiomasFilas', 'IdiomasNota', 'RendimientoNota', 'MinutosFila', 'PausaFrase', 'PausaFraseValor',
                      'PausaParrafo', 'PausaParrafoValor', 'Restablecer',
                      'AtajosFilas', 'BtnAtajosRestablecer', 'AtajosAviso', 'AcercaVersion', 'BtnDiagnostico', 'BtnActualizar', 'BtnGitHub',
                      'ActualizarNota', 'BtnInstalarUpdate',
                      'TerminoPalabra', 'TerminoDice', 'TerminoDiceEtiqueta', 'BtnTerminoProbar', 'BtnTerminoGuardar',
                      'BtnTerminoQuitar', 'TerminoNota', 'DicMotorNota', 'DicBuscar', 'DicLista', 'DicConteo',
                      'TraduccionNota', 'TraduccionOpciones', 'TraduccionDetalle', 'TradCalidadFila', 'TradBasica', 'TradAlta',
                      'TradPrioridadFila', 'TradMinutosFila', 'TradModeloFila', 'DicPanelFila', 'TradModelos', 'TradDondeFila', 'TradDondeGpu',
                      'BtnMedir', 'MedirNota', 'VozLentaFila', 'VozLentaNota', 'BtnVozRapida',
                      'AnkiRuta', 'BtnAnkiCambiar', 'BtnAnkiAbrir', 'AcercaCreditos', 'BtnNotice',
                      'AvanzadoVoz', 'AvanzadoTradTarjeta', 'AvanzadoTradModelo', 'BtnVozPropia', 'BtnGuia', 'BtnReiniciar',
                      'AvisoUpdateFila', 'BtnAgregarVoz', 'BtnCrearVoz', 'CrearVozForm', 'BtnVozGrabacion', 'VozGrabacionNombre',
                      'VozNombre', 'VozIdiomas', 'VozModeloNuestro', 'VozModeloOtro', 'VozModeloFila', 'BtnVozModelo', 'VozModeloNota',
                      'VozPermiso', 'BtnVozCrear')) {
    $aj[$nombre] = $ajustesVentana.FindName($nombre)
}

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
        $r = Resolve-LanguageVoice -Settings $settings -Lang $lang -Voices $voces -Runtime $conEntorno -VramGB $vramGB -MinVramGB ([double]$settings.QwenMinVramGB)
        if ($r.Engine -eq 'qwen') { $conQwen.Add($nombre) }
        elseif ($r.Reason) {
            $porque = $(if ($conEntorno -and $vramGB -lt [double]$settings.QwenMinVramGB) {
                    (T 'la tarjeta gráfica tiene {0:N1} GB y esa voz pide {1}') -f $vramGB, [double]$settings.QwenMinVramGB
                } else { T 'no está la voz elegida' })
            $lineas.Add(((T '{0}: {1}, se lee con Piper.') -f $nombre, $porque))
        }
    }
    if ($conQwen.Count -gt 0) { $lineas.Insert(0, ((T 'Ahora con Qwen3-TTS: {0}. Piper lee lo demás y mientras otro paso ocupa la tarjeta gráfica.') -f ($conQwen -join ', '))) }
    elseif ($lineas.Count -eq 0) { $lineas.Add((T 'Ahora todos los idiomas leen con Piper.')) }
    $aj.MotorNota.Text = ($lineas -join "`n")
}

function Update-RendimientoNota {
    $ahorroElegido = ([string]$settings.Performance) -eq 'ahorro'
    $aj.MinutosFila.Visibility = $(if ($ahorroElegido) { 'Visible' } else { 'Collapsed' })
    if (-not ((Test-QwenRuntime -QwenVoice $qwenVoice) -and $vramGB -ge [double]$settings.QwenMinVramGB)) {
        $aj.RendimientoNota.Text = (T 'Solo cambia algo con las voces de Qwen3-TTS: Piper apenas usa recursos.')
    } elseif ($ahorroElegido) {
        $aj.RendimientoNota.Text = (T 'La voz de Qwen3-TTS se carga al leer (la primera lectura espera unos 20 s) y se libera tras el tiempo de abajo sin leer. Sin lecturas no ocupa la tarjeta ni la memoria.')
    } else {
        $aj.RendimientoNota.Text = (T 'La voz de Qwen3-TTS queda cargada: cada lectura empieza en 1 o 2 s. Ocupa unos 5 GB de la tarjeta y 2,3 GB de RAM, y los cede si otro programa los necesita.')
    }
}

function Update-TraduccionPanel {
    # Solo se ve lo que el equipo puede usar: sin traductor instalado, un aviso;
    # Básica y Alta segun lo instalado; la prioridad de la tarjeta, si la voz
    # propia y el mejor traductor no caben juntos (lo dice el hilo de
    # traduccion); el modelo, con mas de uno; la tarjeta, con NVIDIA.
    $s = $sync.TranslateStatus
    $instalados = [string[]]@()
    if ($null -ne $s -and $null -ne $s.Installed) { $instalados = [string[]]$s.Installed }
    if ($instalados.Count -eq 0) {
        $instalados = [string[]]@(Get-InstalledTranslators -TranslateDir $paths.TranslateDir | ForEach-Object { [string]$_.Id })
    }
    $hayBasico = $instalados -contains 'bergamot'
    $modelos = @($instalados | Where-Object { $_ -ne 'bergamot' })

    if ($instalados.Count -eq 0) {
        $aj.TraduccionOpciones.Visibility = 'Collapsed'
        $aj.TraduccionNota.Text = (T 'No hay ningún traductor instalado. «Instalar o reparar las voces», en el menú Inicio, también instala la traducción.')
        return
    }
    $aj.TraduccionOpciones.Visibility = 'Visible'
    $atajo = [string](Get-ConfiguredHotkeys -Settings $settings).translate
    if ($atajo) {
        $aj.TraduccionNota.Text = (T 'Selecciona un texto en inglés o en español y pulsa {0}: se traduce al otro idioma y se lee. Funciona sin conexión.') -f $atajo
    } else {
        $aj.TraduccionNota.Text = (T 'El atajo de traducir está desactivado: ponle uno en Atajos de teclado.')
    }

    $aj.TraduccionDetalle.Visibility = $(if ([bool]$settings.Translate) { 'Visible' } else { 'Collapsed' })
    $aj.TradBasica.Visibility = $(if ($hayBasico) { 'Visible' } else { 'Collapsed' })
    $aj.TradAlta.Visibility = $(if ($modelos.Count -gt 0) { 'Visible' } else { 'Collapsed' })
    $aj.TradCalidadFila.Visibility = $(if ($hayBasico -and $modelos.Count -gt 0) { 'Visible' } else { 'Collapsed' })
    $aj.TradPrioridadFila.Visibility = $(if ($null -ne $s -and [bool]$s.PriorityNeeded) { 'Visible' } else { 'Collapsed' })
    # Los minutos solo se cambian con la vuelta activada.
    $aj.TradMinutosFila.IsEnabled = [bool]$settings.TranslateAutoReturn
    $aj.TradMinutosFila.Opacity = $(if ([bool]$settings.TranslateAutoReturn) { 1.0 } else { 0.45 })
    foreach ($opcion in $aj.TradModelos.Children) {
        if ([string]$opcion.Tag -ne '') { $opcion.Visibility = $(if ($instalados -contains [string]$opcion.Tag) { 'Visible' } else { 'Collapsed' }) }
    }
    $aj.TradModeloFila.Visibility = $(if ($modelos.Count -gt 1) { 'Visible' } else { 'Collapsed' })
    $aj.TradDondeFila.Visibility = $(if ($modelos.Count -gt 0) { 'Visible' } else { 'Collapsed' })
    $aj.TradDondeGpu.Visibility = $(if ($vramGB -gt 0) { 'Visible' } else { 'Collapsed' })
    Update-MedirNota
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
        if ([string]$Evento.State -ne 'start') { try { Update-VozAviso } catch { } }
    }
    $aj.BtnMedir.IsEnabled = -not $script:midiendo
    if ($script:midiendo) {
        $aj.MedirNota.Text = (T 'Midiendo... puede tardar unos minutos.')
        return
    }
    if ($script:medirError) {
        $aj.MedirNota.Text = (T 'No se pudo medir: {0}') -f $script:medirError
        $script:medirError = ''
        return
    }
    $archivo = Join-Path $paths.RuntimeDir 'perfil_equipo.json'
    $perfil = $null
    if ([IO.File]::Exists($archivo)) {
        try { $perfil = [IO.File]::ReadAllText($archivo) | ConvertFrom-Json } catch { $perfil = $null }
    }
    if ($null -ne $perfil -and $perfil.fecha) {
        $n = @($perfil.combinaciones.PSObject.Properties).Count
        $aj.MedirNota.Text = (T 'Medido el {0}: {1} combinaciones.') -f $perfil.fecha, $n
    } else {
        $aj.MedirNota.Text = (T 'Sin medir: se usan las cifras de un equipo de referencia.')
    }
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
# Opciones de pastilla: cada grupo es un ajuste. Tag es el valor de cada una.
# --------------------------------------------------------------------------
$gruposAjustes = @{
    IdiomaUI    = @{ Clave = 'Language'; Aplicar = { param($v) Restart-Lector } }
    Principal   = @{ Clave = 'MainLanguage'; Aplicar = { param($v) Request-SynthApply } }
    Segundo     = @{ Clave = 'SecondLanguage'; Aplicar = { param($v) Request-SynthApply } }
    Tema        = @{ Clave = 'Theme'; Aplicar = { param($v) Set-AppTheme } }
    Acento      = @{ Clave = 'Accent'; Aplicar = { param($v) Set-AppTheme } }
    Escala      = @{ Clave = 'PlayerScale'; Tipo = 'double'; Aplicar = { param($v) Set-PlayerScale $v; Update-PlayerLayout } }
    Panel       = @{ Clave = 'PanelOnShow' }
    # Las opciones avanzadas (1.5.2): solo se muestran u ocultan.
    Avanzadas   = @{ Clave = 'ShowAdvancedSettings'; Tipo = 'bool'; Aplicar = { param($v) Update-Avanzadas } }
    # La palabra que se lee (1.5.1): el reproductor lee el ajuste en cada
    # pulso, asi que se aplica al momento.
    Palabra     = @{ Clave = 'HighlightWord'; Tipo = 'bool'; Aplicar = { param($v) if (-not $v) { Clear-WordHighlight } } }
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
    TradCalidad   = @{ Clave = 'TranslateQuality'; Aplicar = { param($v) $translateConfig.Quality = [string]$v } }
    TradPrioridad = @{ Clave = 'TranslatePriority'; Aplicar = { param($v) $translateConfig.Priority = [string]$v } }
    TradVuelta    = @{ Clave = 'TranslateAutoReturn'; Tipo = 'bool'; Aplicar = { param($v) $translateConfig.AutoReturn = [bool]$v; Update-TraduccionPanel } }
    TradMinutos   = @{ Clave = 'TranslateReturnMinutes'; Tipo = 'double'; Aplicar = { param($v) $translateConfig.ReturnMinutes = [double]$v } }
    # El modo subtitulos guarda tambien el ajuste viejo (modo practica), con
    # el mismo valor, para que una version anterior lo lea igual.
    TradPractica  = @{ Clave = 'TranslateSubtitles'; Tipo = 'bool'; Tambien = 'TranslatePractice' }
    # La marca del texto pequeno de una traduccion (1.5.3): se vuelve a pintar
    # al momento.
    TradMarca     = @{ Clave = 'TranslateMarkOther'; Aplicar = { param($v)
            if ($null -ne $state.Translation -and $null -ne $state.Translation.Pairs) { foreach ($p in $state.Translation.Pairs) { $p.Mark = $null } }
            Update-Highlight -Force } }
    DicPanel      = @{ Clave = 'DictionaryPanel'; Tipo = 'bool'; Aplicar = { param($v) $translateConfig.DictEnabled = [bool]$v } }
    TradModelo    = @{ Clave = 'TranslateModel'; Aplicar = { param($v) $translateConfig.Model = [string]$v } }
    TradDonde     = @{ Clave = 'TranslateDevice'; Aplicar = { param($v) $translateConfig.Where = [string]$v } }
    DicIdioma   = @{ Clave = ''; Defecto = 'es'; Aplicar = { param($v) $script:dicIdioma = $v; Update-DicLista } }
    DicMotor    = @{ Clave = ''; Defecto = 'piper'; Aplicar = { param($v) $script:dicMotor = $v; Update-DicLista } }
}

function Update-DiccionarioAjuste {
    # "Diccionario en el panel" solo se muestra si esta instalado.
    $aj.DicPanelFila.Visibility = $(if ($script:dictAvailable) { 'Visible' } else { 'Collapsed' })
}

function Sync-OpcionesAjuste {
    # Marca en el panel de ajustes la opcion de un grupo que corresponde al
    # valor actual, cuando el ajuste cambio desde otro sitio (los botones del
    # reproductor).
    param([string]$Grupo)

    $g = $gruposAjustes[$Grupo]
    if ($null -eq $g -or -not $g.Clave) { return }
    $script:cargandoAjustes = $true
    try {
        foreach ($opcion in @(Get-OpcionesAjuste $ajustesVentana)) {
            if ($opcion.GroupName -ne $Grupo) { continue }
            $valor = ConvertTo-ValorAjuste ([string]$opcion.Tag) $g.Tipo
            $opcion.IsChecked = (Test-MismoValor $settings[$g.Clave] $valor)
        }
    } finally {
        $script:cargandoAjustes = $false
    }
}

function ConvertTo-ValorAjuste {
    param([string]$Texto, [string]$Tipo)
    switch ($Tipo) {
        'double' { return [double]::Parse($Texto, $invariante) }
        'bool'   { return $Texto -eq 'True' }
        default  { return $Texto }
    }
}

function Test-MismoValor {
    param($Actual, $Valor)
    if (($Actual -is [ValueType]) -and ($Valor -is [double])) {
        return [Math]::Abs([double]$Actual - $Valor) -lt 0.001
    }
    return ([string]$Actual) -ieq ([string]$Valor)
}

function Get-OpcionesAjuste {
    # Todas las pastillas del panel, tambien las que estan dentro de otras cajas.
    param($Nodo)
    foreach ($hijo in [Windows.LogicalTreeHelper]::GetChildren($Nodo)) {
        if ($hijo -is [Windows.Controls.RadioButton]) { $hijo }
        if ($hijo -is [Windows.DependencyObject]) { Get-OpcionesAjuste $hijo }
    }
}

# Las voces de Piper que hay en voices\: "es_MX-claude-high" se muestra como
# "claude · MX · alta".
$calidades = @{ x_low = (T 'muy baja'); low = (T 'baja'); medium = (T 'media'); high = (T 'alta') }
$idiomasActivos = @(@($settings.Languages) | ForEach-Object { ([string]$_).ToLowerInvariant() })

function Get-VozEtiqueta {
    # Como se muestra una voz: "claude · MX · alta"; un nombre que no tiene esa
    # forma, tal cual. La usan las pastillas y el aviso de la voz lenta, que
    # antes decia el nombre tecnico.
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
    $lang = [string]$sender.Tag.Lang
    $key = [string]$sender.Tag.Key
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
}

function New-AjusteTexto {
    param([string]$Texto, [string]$Estilo = 'Nota')
    $b = New-Object Windows.Controls.TextBlock
    $b.Style = $ajustesVentana.FindResource($Estilo)
    $b.Text = $Texto
    $b.TextWrapping = 'Wrap'
    return $b
}

function New-CalidadTexto {
    # El rotulo de cada grupo de voces de un idioma.
    param([string]$Texto)
    $b = New-AjusteTexto -Texto $Texto
    $b.Margin = New-Object Windows.Thickness(0, 6, 0, 3)
    return $b
}

function New-AjusteBoton {
    param([string]$Texto, $Etiqueta, [scriptblock]$AlPulsar)
    $b = New-Object Windows.Controls.Button
    $b.Content = $Texto
    $b.Tag = $Etiqueta
    $b.Padding = New-Object Windows.Thickness(12, 3, 12, 3)
    $b.Margin = New-Object Windows.Thickness(0, 4, 0, 0)
    $b.HorizontalAlignment = 'Left'
    $b.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'T_14FFFFFF')
    $b.Add_Click($AlPulsar)
    return $b
}

function Add-VozPastilla {
    param($Caja, [string]$Lang, [string]$Key, [string]$Fabrica, [string]$Elegida, [bool]$Disponible = $true, [string]$Aviso = '')
    $opcion = New-Object Windows.Controls.RadioButton
    $opcion.GroupName = "Modelo_$Lang"
    $opcion.Tag = @{ Lang = $Lang; Key = $Key; Fabrica = $Fabrica }
    $opcion.Content = Get-VoiceName -Settings $settings -Key $Key -Default $Fabrica
    $opcion.ToolTip = $(if ($Aviso) { $Aviso } else { $Key.Substring($Key.IndexOf(':') + 1) })
    $opcion.IsEnabled = $Disponible
    $opcion.IsChecked = ($Key -eq $Elegida)
    $opcion.Add_Checked($script:alElegirVoz)
    [void]$Caja.Children.Add($opcion)
}

function Update-IdiomasVoces {
    # Un bloque por idioma instalado, con sus voces por calidad. Se rehace
    # entero tras cada cambio: es barato y no hay estado que se desfase.
    $aj.IdiomasFilas.Children.Clear()
    $voces = @(Get-QwenVoiceFolders -WorkDir ([string]$settings.QwenWorkDir) -RuntimeDir $paths.RuntimeDir)
    $conEntorno = Test-QwenRuntime -QwenVoice $qwenVoice
    $conTarjeta = $vramGB -ge [double]$settings.QwenMinVramGB
    $avisoQwen = $(if (-not $conEntorno) { T 'Falta Qwen3-TTS: ver Crea tu propia voz.' } elseif (-not $conTarjeta) { T 'La tarjeta gráfica de este equipo no alcanza.' } else { '' })
    $instaladas = @(Get-ChildItem -LiteralPath $paths.VoicesDir -Filter '*.onnx' -ErrorAction SilentlyContinue | Sort-Object Name |
        Where-Object { Test-Path -LiteralPath ($_.FullName + '.json') } | ForEach-Object { $_.BaseName })
    $agregadas = @(Get-ChildItem -LiteralPath $paths.VoicesDir -Filter '*.agregada' -ErrorAction SilentlyContinue | ForEach-Object { $_.BaseName })
    $visibles = @(Select-VisibleVoice -Names $instaladas -Added $agregadas -Configured (@($settings.VoiceEs, $settings.VoiceEn) + @($(if ($settings.Voices) { $settings.Voices.Values }))))

    foreach ($lang in @(Get-IdiomasDeAjustes)) {
        $nombre = Get-LanguageName -Catalog $languageCatalog -Lang $lang
        if ((Get-LanguageStatus -Catalog $languageCatalog -Lang $lang) -eq 'demo') { $nombre = "$nombre (demo)" }

        $fila = New-Object Windows.Controls.DockPanel
        $fila.Margin = New-Object Windows.Thickness(0, 12, 0, 0)
        if ($lang -ne 'es') {
            $quitar = New-AjusteBoton -Texto (T 'Quitar') -Etiqueta $lang -AlPulsar { param($x, $e) Start-CambioDeIdioma -Lang $x.Tag -Agregar $false }
            $quitar.IsEnabled = ($null -eq $script:idiomaEnMarcha)
            [Windows.Controls.DockPanel]::SetDock($quitar, 'Right')
            [void]$fila.Children.Add($quitar)
        }
        $titulo = New-AjusteTexto -Texto $nombre -Estilo 'Etiqueta'
        $titulo.Margin = New-Object Windows.Thickness(0)
        $titulo.FontWeight = 'Bold'
        $titulo.VerticalAlignment = 'Center'
        [void]$fila.Children.Add($titulo)
        [void]$aj.IdiomasFilas.Children.Add($fila)

        # La voz marcada: la que se pidio; con 'auto', la que se esta usando.
        $pedido = Get-RequestedEngine -Settings $settings -Lang $lang
        $piperElegida = Get-LanguageVoiceName -Settings $settings -Lang $lang -Default (Get-LanguageDefaultVoice -Catalog $languageCatalog -Lang $lang)
        $r = Resolve-LanguageVoice -Settings $settings -Lang $lang -Voices $voces -Runtime $conEntorno -VramGB $vramGB -MinVramGB ([double]$settings.QwenMinVramGB)
        $elegida = $(if ($pedido -eq 'qwen') { 'qwen:' + (Get-ChosenQwenVoice -Settings $settings -Lang $lang) }
            elseif ($r.Engine -eq 'qwen') { 'qwen:' + $r.VoiceId }
            else { 'piper:' + $piperElegida })

        if (Test-LanguageHighOnly -Catalog $languageCatalog -Lang $lang) {
            # La voz de Piper de este idioma no paso las pruebas (SoloAlta).
            [void]$aj.IdiomasFilas.Children.Add((New-AjusteTexto -Texto (T 'Este idioma se lee solo con la voz de alta calidad: la voz básica no pasó las pruebas.')))
        } else {
            [void]$aj.IdiomasFilas.Children.Add((New-CalidadTexto -Texto (T 'Básica · cualquier equipo')))
            $caja = New-Object Windows.Controls.WrapPanel
            foreach ($v in @($visibles | Where-Object { $_ -like "$($lang)_*" })) {
                Add-VozPastilla -Caja $caja -Lang $lang -Key "piper:$v" -Fabrica (Get-VozEtiqueta -Nombre $v) -Elegida $elegida
            }
            [void]$aj.IdiomasFilas.Children.Add($caja)
        }

        [void]$aj.IdiomasFilas.Children.Add((New-CalidadTexto -Texto (T 'Alta calidad · tarjeta NVIDIA de 8 GB')))
        $altas = @($voces | Where-Object { $_.Kind -eq 'alta' -and $_.Lang -eq $lang })
        if ($altas.Count -gt 0) {
            $caja = New-Object Windows.Controls.WrapPanel
            foreach ($v in $altas) {
                Add-VozPastilla -Caja $caja -Lang $lang -Key "qwen:$($v.Id)" -Fabrica (Get-VozDeFabrica -Voz $v) -Elegida $elegida -Disponible ($conEntorno -and $conTarjeta) -Aviso $avisoQwen
            }
            [void]$aj.IdiomasFilas.Children.Add($caja)
        } elseif ($conEntorno -and $conTarjeta) {
            $preparar = New-AjusteBoton -Texto (T 'Preparar la voz de alta calidad') -Etiqueta $lang -AlPulsar { param($x, $e) Start-VozAlta -Lang $x.Tag }
            $preparar.IsEnabled = ($null -eq $script:idiomaEnMarcha)
            [void]$aj.IdiomasFilas.Children.Add($preparar)
        } else {
            [void]$aj.IdiomasFilas.Children.Add((New-AjusteTexto -Texto $avisoQwen))
        }

        $propias = @($voces | Where-Object { $_.Kind -eq 'propia' })
        if ($propias.Count -gt 0) {
            [void]$aj.IdiomasFilas.Children.Add((New-CalidadTexto -Texto (T 'Tus voces')))
            $caja = New-Object Windows.Controls.WrapPanel
            foreach ($v in $propias) {
                Add-VozPastilla -Caja $caja -Lang $lang -Key "qwen:$($v.Id)" -Fabrica (Get-VozDeFabrica -Voz $v) -Elegida $elegida -Disponible ($conEntorno -and $conTarjeta) -Aviso $avisoQwen
            }
            [void]$aj.IdiomasFilas.Children.Add($caja)
        }

        $renombrar = New-AjusteBoton -Texto (T 'Cambiar el nombre de la voz elegida') -Etiqueta $lang -AlPulsar { param($x, $e) Show-NombreDeVoz -Boton $x }
        [void]$aj.IdiomasFilas.Children.Add($renombrar)
    }
}

function Get-VozElegidaDeIdioma {
    # La pastilla marcada de un idioma, o $null.
    param([string]$Lang)
    foreach ($hijo in @($aj.IdiomasFilas.Children)) {
        if ($hijo -isnot [Windows.Controls.WrapPanel]) { continue }
        foreach ($o in @($hijo.Children)) {
            if ($o.GroupName -eq "Modelo_$Lang" -and $o.IsChecked) { return $o }
        }
    }
    return $null
}

function Show-NombreDeVoz {
    # La casilla para renombrar la voz marcada, debajo del boton. Vacia,
    # vuelve el nombre de fabrica.
    param($Boton)

    $lang = [string]$Boton.Tag
    $opcion = Get-VozElegidaDeIdioma -Lang $lang
    if ($null -eq $opcion) { return }
    $indice = $aj.IdiomasFilas.Children.IndexOf($Boton)
    $caja = New-Object Windows.Controls.DockPanel
    $caja.Margin = New-Object Windows.Thickness(0, 4, 0, 0)
    $texto = New-Object Windows.Controls.TextBox
    $texto.Style = $ajustesVentana.FindResource('Campo')
    $texto.Text = [string]$opcion.Content
    $texto.MaxLength = 40
    $texto.MinWidth = 180
    $texto.VerticalContentAlignment = 'Center'
    [Windows.Automation.AutomationProperties]::SetName($texto, (T 'Nombre de la voz'))
    $guardar = New-AjusteBoton -Texto (T 'Guardar') -Etiqueta @{ Key = $opcion.Tag.Key; Fabrica = $opcion.Tag.Fabrica; Texto = $texto } -AlPulsar {
        param($x, $e)
        $nuevo = ConvertTo-VoiceName -Text $x.Tag.Texto.Text
        if ($nuevo -eq $x.Tag.Fabrica) { $nuevo = '' }
        Save-Ajuste 'VoiceNames' (Get-VoiceNamesUpdate -Settings $settings -Key $x.Tag.Key -Name $nuevo)
        Update-IdiomasVoces
    }
    $guardar.Margin = New-Object Windows.Thickness(6, 0, 0, 0)
    [Windows.Controls.DockPanel]::SetDock($guardar, 'Right')
    [void]$caja.Children.Add($guardar)
    [void]$caja.Children.Add($texto)
    $Boton.Visibility = 'Collapsed'
    $aj.IdiomasFilas.Children.Insert($indice, $caja)
    [void]$texto.Focus()
    $texto.SelectAll()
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
    param([string]$Texto)
    $aj.IdiomasNota.Text = $Texto
    $aj.IdiomasNota.Visibility = 'Visible'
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
    $respuesta = Invoke-SettingsDialog { [Windows.MessageBox]::Show($ajustesVentana, $pregunta, 'Read Aloud', 'YesNo', 'Question') }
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
    Set-IdiomasNota $(if ($Agregar) { (T 'Instalando {0}: puede tardar unos minutos. Al terminar, Read Aloud se reinicia.') -f $nombre } else { (T 'Quitando {0}...') -f $nombre })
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
    $respuesta = Invoke-SettingsDialog { [Windows.MessageBox]::Show($ajustesVentana, $pregunta, 'Read Aloud', 'YesNo', 'Question') }
    if ($respuesta -ne 'Yes') { return }
    Start-SetupDeVoz -Arguments @('-AddQwenVoice', $Lang) -Lang $Lang `
        -Nota ((T 'Preparando la voz de alta calidad en {0}: unos minutos.') -f $nombre) `
        -Listo ((T 'Lista la voz de alta calidad en {0}: elígela abajo.') -f $nombre)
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
    $aj.VozModeloFila.Visibility = $(if ($aj.VozModeloOtro.IsChecked) { 'Visible' } else { 'Collapsed' })
    $aj.BtnVozCrear.IsEnabled = ($null -eq $script:idiomaEnMarcha) -and [bool]$script:vozNueva.Grabacion -and
        [bool](Get-NombreDeVozNueva) -and [bool]$aj.VozPermiso.IsChecked -and
        (-not $aj.VozModeloOtro.IsChecked -or [bool]$script:vozNueva.Modelo)
    $aj.BtnVozCrear.Opacity = $(if ($aj.BtnVozCrear.IsEnabled) { 1.0 } else { 0.45 })
}

function Start-CrearVoz {
    if ($null -ne $script:idiomaEnMarcha) { return }
    $nombre = Get-NombreDeVozNueva
    $idioma = @($aj.VozIdiomas.Children | Where-Object { $_.IsChecked } | ForEach-Object { [string]$_.Tag }) | Select-Object -First 1
    if (-not $nombre -or -not $idioma -or -not $script:vozNueva.Grabacion) { return }
    $argumentos = @('-NewVoice', $idioma, '-Recording', ('"' + $script:vozNueva.Grabacion + '"'), '-VoiceTitle', ('"' + $nombre + '"'))
    if ($aj.VozModeloOtro.IsChecked) { $argumentos += @('-BaseModel', ('"' + $script:vozNueva.Modelo + '"')) }
    $aj.CrearVozForm.Visibility = 'Collapsed'
    Start-SetupDeVoz -Arguments $argumentos -Lang $idioma `
        -Nota ((T 'Creando la voz {0}: alrededor de un minuto. Mientras, se lee con Piper.') -f $nombre) `
        -Listo ((T 'Lista la voz {0}: elígela en Tus voces.') -f $nombre)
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
            ((T '{0} se lee, pero falta su traducción o su diccionario. El detalle queda en read_aloud_piper\runtime\setup.log.') -f $m.Nombre), 'Read Aloud', 'OK', 'Warning') })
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
    foreach ($par in @(@{ Caja = $aj.Principales; Grupo = 'Principal' }, @{ Caja = $aj.Segundos; Grupo = 'Segundo' })) {
        $pastilla = New-Object Windows.Controls.RadioButton
        $pastilla.GroupName = $par.Grupo
        $pastilla.Tag = $codigoIdioma
        $pastilla.Content = Get-LanguageName -Catalog $languageCatalog -Lang $codigoIdioma
        [void]$par.Caja.Children.Add($pastilla)
    }
    $aj.SegundoFila.Visibility = 'Visible'
}

# "Agregar idioma": los que faltan, con lo que se baja.
$faltantes = @($languageCatalog.Codigos | Where-Object { $_ -and $_ -ne 'es' -and $idiomasActivos -notcontains $_ })
foreach ($codigoIdioma in $faltantes) {
    $nombreIdioma = Get-LanguageName -Catalog $languageCatalog -Lang $codigoIdioma
    if ((Get-LanguageStatus -Catalog $languageCatalog -Lang $codigoIdioma) -eq 'demo') { $nombreIdioma = "$nombreIdioma (demo)" }
    $fila = New-Object Windows.Controls.DockPanel
    $fila.Margin = New-Object Windows.Thickness(0, 2, 0, 2)
    $boton = New-AjusteBoton -Texto (T 'Agregar') -Etiqueta $codigoIdioma -AlPulsar { param($x, $e) Start-CambioDeIdioma -Lang $x.Tag -Agregar $true }
    $boton.Margin = New-Object Windows.Thickness(0)
    [Windows.Controls.DockPanel]::SetDock($boton, 'Right')
    [void]$script:botonesDeIdioma.Add($boton)
    $texto = New-AjusteTexto -Texto ((T '{0}: {1} MB (voz básica, traducción y diccionario)') -f $nombreIdioma, [int][Math]::Ceiling((Get-TamanoDeIdioma -Lang $codigoIdioma).Bytes / 1e6)) -Estilo 'Etiqueta'
    $texto.Margin = New-Object Windows.Thickness(0, 0, 8, 0)
    $texto.VerticalAlignment = 'Center'
    [void]$fila.Children.Add($boton)
    [void]$fila.Children.Add($texto)
    [void]$aj.IdiomasNuevos.Children.Add($fila)
}
[void]$aj.IdiomasNuevos.Children.Add((New-AjusteTexto -Texto $(if ($faltantes.Count -gt 0) { T 'La voz de alta calidad se prepara después, en su idioma. Las voces y los diccionarios son de otros proyectos.' } else { T 'No hay más idiomas por agregar en esta versión.' })))
$aj.BtnAgregarIdioma.Add_Click({
    $aj.IdiomasNuevos.Visibility = $(if ($aj.IdiomasNuevos.Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' })
})
foreach ($codigoIdioma in @(Get-IdiomasDeAjustes)) {
    $pastilla = New-Object Windows.Controls.RadioButton
    $pastilla.GroupName = 'VozIdioma'
    $pastilla.Tag = $codigoIdioma
    $pastilla.Content = Get-LanguageName -Catalog $languageCatalog -Lang $codigoIdioma
    $pastilla.IsChecked = ($codigoIdioma -eq 'es')
    [void]$aj.VozIdiomas.Children.Add($pastilla)
}
[void]$script:botonesDeIdioma.Add($aj.BtnAgregarVoz)
[void]$script:botonesDeIdioma.Add($aj.BtnCrearVoz)
$aj.BtnAgregarVoz.Add_Click({ Start-AgregarVoz })
$aj.BtnCrearVoz.Add_Click({
    if (-not (Test-QwenRuntime -QwenVoice $qwenVoice)) { Set-IdiomasNota (T 'Falta Qwen3-TTS: ver Crea tu propia voz.'); return }
    $aj.CrearVozForm.Visibility = $(if ($aj.CrearVozForm.Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' })
    Update-CrearVoz
})
$aj.BtnVozGrabacion.Add_Click({
    $ruta = Show-ArchivoDeAjustes -Titulo (T 'Elegir la grabación') -Filtro ((T 'Audio') + '|*.wav;*.flac;*.mp3;*.ogg')
    if (-not $ruta) { return }
    $script:vozNueva.Grabacion = $ruta
    $aj.VozGrabacionNombre.Text = Split-Path -Leaf $ruta
    $aj.VozGrabacionNombre.Visibility = 'Visible'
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
$aj.VozPermiso.Add_Click({ Update-CrearVoz })
$aj.VozModeloNuestro.Add_Checked({ Update-CrearVoz })
$aj.VozModeloOtro.Add_Checked({ Update-CrearVoz })
$aj.BtnVozCrear.Add_Click({ Start-CrearVoz })
Update-IdiomasVoces

# Al elegir una pastilla: guarda su ajuste y lo aplica. Tambien para las que
# se agregan despues (la voz mas rapida, abajo).
$script:alElegirOpcion = {
    param($sender, $e)
    if ($script:cargandoAjustes) { return }
    $g = $gruposAjustes[$sender.GroupName]
    $v = ConvertTo-ValorAjuste ([string]$sender.Tag) $g.Tipo
    if ($g.Voz) { Save-VozIdioma $g.Voz $v }
    elseif ($g.Clave -ne '') { Save-Ajuste $g.Clave $v }
    if ($g.Tambien) { Save-Ajuste $g.Tambien $v }
    if ($g.Aplicar) { & $g.Aplicar $v }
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
    if ($null -ne $script:vozBajando) { return }
    $voces = @{ es = [string]$settings.VoiceEs; en = [string]$settings.VoiceEn }
    $nombres = @(Get-ChildItem -LiteralPath $paths.VoicesDir -Filter '*.onnx' -ErrorAction SilentlyContinue | ForEach-Object { $_.BaseName })
    $script:vozConsejos = @(Get-SlowVoiceAdvice -Voices $voces -Speeds (Read-VoiceSpeeds -Path $paths.VoiceSpeedFile) -Installed $nombres)
    if ($script:vozConsejos.Count -eq 0) {
        $aj.VozLentaFila.Visibility = 'Collapsed'
        return
    }
    $lineas = foreach ($c in $script:vozConsejos) {
        (T 'En este equipo, la voz {0} tarda {1:N1} veces lo que dura su audio: la lectura espera entre frases. La más rápida es {2}.') -f (Get-VozEtiqueta -Nombre $c.Voice), [double]$c.Factor, (Get-VozEtiqueta -Nombre $c.Faster)
    }
    $aj.VozLentaNota.Text = ($lineas -join "`n")
    $aj.BtnVozRapida.IsEnabled = $true
    $aj.VozLentaFila.Visibility = 'Visible'
}

function Set-VozElegida {
    # Pasa un idioma a otra voz (ya instalada): el ajuste, su pastilla y los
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
            $aj.VozLentaNota.Text = (T 'No se pudo bajar la voz: {0}') -f $_.Exception.Message
            return
        }
        $script:vozBajando = @{ Proceso = $proceso; Consejo = $c }
        $aj.BtnVozRapida.IsEnabled = $false
        $aj.VozLentaNota.Text = $(if ($c.FasterInstalled) { (T 'Comprobando y midiendo la voz {0}...') -f (Get-VozEtiqueta -Nombre $c.Faster) } else { (T 'Bajando la voz {0} (unos 60 MB) y midiéndola...') -f (Get-VozEtiqueta -Nombre $c.Faster) })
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
        $aj.VozLentaNota.Text = (T 'No se pudo bajar la voz: el detalle queda en read_aloud_piper\runtime\setup.log.')
    }
})

$aj.BtnVozRapida.Add_Click({ Start-VozRapida })

# "Alta" comparte clave con "alta" (la calidad de las voces de Piper, en
# minuscula) en la tabla de textos, que no distingue mayusculas.
if ((Get-UiLanguage) -eq 'en') { $aj.TradAlta.Content = 'High' }

# Los modelos de lenguaje del catalogo, para la seccion avanzada de la
# traduccion. Update-TraduccionPanel deja a la vista solo los instalados.
$nombresModelo = @{ 'hymt2-1.8b' = 'Hy-MT2 1.8B'; 'hymt2-7b' = 'Hy-MT2 7B'; 'translategemma-4b' = 'TranslateGemma 4B' }
foreach ($modelo in @(Get-TranslatorCatalog | Where-Object { $_.Engine -eq 'llama' })) {
    $opcion = New-Object Windows.Controls.RadioButton
    $opcion.GroupName = 'TradModelo'
    $opcion.Tag = [string]$modelo.Id
    $opcion.Content = $(if ($nombresModelo.ContainsKey($modelo.Id)) { $nombresModelo[$modelo.Id] } else { [string]$modelo.Id })
    $opcion.Visibility = 'Collapsed'
    [void]$aj.TradModelos.Children.Add($opcion)
}

foreach ($opcion in @(Get-OpcionesAjuste $ajustesVentana)) {
    $grupo = $gruposAjustes[$opcion.GroupName]
    if ($null -eq $grupo) { continue }
    $valor = ConvertTo-ValorAjuste ([string]$opcion.Tag) $grupo.Tipo
    if ($grupo.Clave -eq '') {
        if ([string]$opcion.Tag -eq $grupo.Defecto) { $opcion.IsChecked = $true }
    } elseif (Test-MismoValor $settings[$grupo.Clave] $valor) { $opcion.IsChecked = $true }

    $opcion.Add_Checked($script:alElegirOpcion)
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
# Ventana.
# --------------------------------------------------------------------------
function Show-SettingsWindow {
    # Sin -Mostrar, la tuerca la abre y la cierra; con -Mostrar (acceso directo
    # del escritorio, orden 'settings') solo la muestra y la trae al frente.
    param([switch]$Mostrar)

    if ($ajustesVentana.IsVisible) {
        if ($Mostrar) { [void]$ajustesVentana.Activate(); return }
        $ajustesVentana.Hide()
        return
    }

    $script:cargandoAjustes = $true
    try {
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
    Update-VozAviso
    Update-TraduccionPanel
    Update-DiccionarioAjuste
    Update-AnkiRuta
    Update-AcercaCreditos
    Update-AtajosLista
    Update-DicLista
    $aj.AcercaVersion.Text = 'Read Aloud ' + (Get-ReadAloudVersion -Root $paths.Root)

    $area = [Windows.SystemParameters]::WorkArea
    $aj.Scroll.MaxHeight = [Math]::Max(240, $area.Height - 200)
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
$ajustesVentana.Add_KeyDown({ param($sender, $e); if ($e.Key -eq 'Escape') { $ajustesVentana.Hide() } })
$aj.Titulo.Add_MouseLeftButtonDown({ try { $ajustesVentana.DragMove() } catch { } })


# --------------------------------------------------------------------------
# Atajos y "Acerca de". La red solo se toca al pulsar "Buscar actualizaciones"
# y "Descargar e instalar"; Read Aloud no consulta nada por su cuenta.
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
    if ($script:tray) { $script:tray.Text = $(if ($leer) { 'Read Aloud - {0} para leer' -f $leer.Text } else { 'Read Aloud' }) }
}

function Update-AtajosLista {
    $acciones = Get-HotkeyActions
    $aj.AtajosFilas.Children.Clear()
    $fallidos = New-Object System.Collections.Generic.List[string]
    $conAltGr = New-Object System.Collections.Generic.List[string]

    foreach ($e in $script:hotkeyReport) {
        $fila = New-Object Windows.Controls.Grid
        $fila.Margin = '0,2,0,2'
        $c1 = New-Object Windows.Controls.ColumnDefinition
        $c2 = New-Object Windows.Controls.ColumnDefinition
        $c2.Width = [Windows.GridLength]::new(160)
        [void]$fila.ColumnDefinitions.Add($c1)
        [void]$fila.ColumnDefinitions.Add($c2)

        $etiqueta = New-Object Windows.Controls.TextBlock
        $etiqueta.Text = (T $acciones[$e.Action].Label)
        $etiqueta.VerticalAlignment = 'Center'
        $etiqueta.FontFamily = 'Segoe UI'
        $etiqueta.FontSize = 12
        $etiqueta.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'T_E6E6EA')
        [void]$fila.Children.Add($etiqueta)

        $boton = New-Object Windows.Controls.Button
        [Windows.Controls.Grid]::SetColumn($boton, 1)
        $boton.Tag = $e.Action
        $boton.Padding = '8,4,8,4'
        $boton.HorizontalContentAlignment = 'Left'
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
        [Windows.Automation.AutomationProperties]::SetName($boton, ((T '{0}: {1}. Haz clic para cambiarlo.') -f $etiqueta.Text, $boton.Content))
        $boton.Add_Click({ param($sender, $e2) Start-HotkeyRecording $sender })
        [void]$fila.Children.Add($boton)
        [void]$aj.AtajosFilas.Children.Add($fila)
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
$script:ajustesFueraTimer = New-Object Windows.Threading.DispatcherTimer
$script:ajustesFueraTimer.Interval = [TimeSpan]::FromMilliseconds(25)
$script:ajustesFueraTimer.Add_Tick({
    $frente = [ReadAloud.SettingsPointer]::GetForegroundWindow()
    $pulsado = (([ReadAloud.SettingsPointer]::GetAsyncKeyState(1) -bor
                 [ReadAloud.SettingsPointer]::GetAsyncKeyState(2)) -band 0x8000) -ne 0
    if ($ajustesVentana.IsVisible -and -not $script:dialogoAjustesAbierto) {
        $hwnd = (New-Object Windows.Interop.WindowInteropHelper($ajustesVentana)).Handle
        $cambio = $frente -ne $script:ajustesFrente -and $frente -ne $hwnd
        if ($cambio -or ($pulsado -and -not $script:ajustesRatonPulsado)) {
            $cursor = [Windows.Forms.Cursor]::Position
            $punto = $ajustesVentana.PointFromScreen([Windows.Point]::new($cursor.X, $cursor.Y))
            if ($punto.X -lt 0 -or $punto.Y -lt 0 -or
                $punto.X -ge $ajustesVentana.ActualWidth -or $punto.Y -ge $ajustesVentana.ActualHeight) {
                $ajustesVentana.Hide()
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
    if (-not $script:dialogoAjustesAbierto) {
        $ajustesVentana.Hide()
    }
})
# El reproductor puede recibir clics sin activar su ventana.
$window.Add_PreviewMouseDown({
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
    $aj.ActualizarNota.Visibility = $(if ($Texto) { 'Visible' } else { 'Collapsed' })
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
    $aj.TerminoNota.Text = $Texto
    $aj.TerminoNota.Visibility = $(if ($Texto) { 'Visible' } else { 'Collapsed' })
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
    if ($null -eq $aj.DicLista) { return }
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
    $aj.TerminoDiceEtiqueta.Text = (T 'Cómo se dice con ') + $voz
    $idiomaClave = $script:dicIdioma
    $motorActual = $engines[$idiomaClave]
    if ($script:dicMotor -eq 'qwen' -and $motorActual -ne 'qwen') {
        $aj.DicMotorNota.Text = (T 'Ahora este idioma lee con Piper: lo de la voz propia se aplicará cuando la uses.')
    } elseif ($script:dicMotor -eq 'piper' -and $motorActual -eq 'qwen') {
        $aj.DicMotorNota.Text = (T 'Ahora este idioma lee con la voz propia: lo de Piper se aplicará cuando lo uses.')
    } else {
        $aj.DicMotorNota.Text = ''
    }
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

$aj.BtnGitHub.Add_Click({ Start-Process 'https://github.com/DuqueOM/read_aloud' })

# La guia de uso y la de la voz propia, en GitHub (se ven con sus imagenes;
# en la carpeta de la app tambien estan, en docs\). Reiniciar: lo mismo que
# al cambiar el idioma (1.5.2).
$aj.BtnGuia.Add_Click({ try { Start-Process (Get-DocUrl -Name 'guia.md') } catch { Write-DaemonLog ('No se pudo abrir la guia: {0}' -f $_.Exception.Message) } })
$aj.BtnVozPropia.Add_Click({ try { Start-Process (Get-DocUrl -Name 'voz-personalizada.md') } catch { Write-DaemonLog ('No se pudo abrir la guia de la voz: {0}' -f $_.Exception.Message) } })
$aj.BtnReiniciar.Add_Click({ Restart-Lector -Motivo 'el boton Reiniciar de los ajustes' })

function Update-Avanzadas {
    # Muestra u oculta las opciones tecnicas (ShowAdvancedSettings). Lo que
    # cada fila ya muestra u oculta por su cuenta (la prioridad de la tarjeta
    # sin tarjeta, los minutos en el modo rapido) sigue igual dentro.
    $ver = $(if ([bool]$settings.ShowAdvancedSettings) { 'Visible' } else { 'Collapsed' })
    foreach ($n in 'AvanzadoVoz', 'AvanzadoTradTarjeta', 'AvanzadoTradModelo') {
        if ($null -ne $aj[$n]) { $aj[$n].Visibility = $ver }
    }
}
Update-Avanzadas

# --------------------------------------------------------------------------
# El archivo para Anki del diccionario del panel (DictionaryAnkiFile): donde
# esta, cambiarlo y abrir su carpeta.
# --------------------------------------------------------------------------
function Update-AnkiRuta {
    $aj.AnkiRuta.Text = Get-AnkiFilePath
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
    $aj.AcercaCreditos.Text = ($lineas -join "`n")
}

$aj.BtnNotice.Add_Click({
    $notice = Join-Path $paths.Root 'NOTICE'
    try { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $notice + '"') } catch { Write-DaemonLog ('No se pudo abrir NOTICE ({0}).' -f $_.Exception.Message) }
})

function Update-ActualizarFila {
    # "Avisarme cuando haya una version nueva" solo con "Actualizar solo" en
    # No: con Si ya se instala sola (1.5.4).
    $aj.AvisoUpdateFila.Visibility = $(if ([bool]$settings.UpdateAuto) { 'Collapsed' } else { 'Visible' })
}
Update-ActualizarFila

function Search-Updates {
    # Consulta el ultimo release y deja el resultado en la seccion Acerca de.
    # La usan el boton y el aviso de la bandeja.
    $aj.BtnInstalarUpdate.Visibility = 'Collapsed'
    $script:actualizacion = $null
    $script:actualizacionRelease = $null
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


$aj.BtnInstalarUpdate.Add_Click({
    if ($null -eq $script:actualizacion) { return }
    # En una copia de git no se corre el instalador: dejaria una segunda
    # instalacion en otra carpeta (1.5.4). Se pone al dia con git y se
    # reinicia, como "Actualizar solo".
    if ((Get-AutoUpdateKind -Root $paths.Root) -eq 'git') {
        Start-AutoUpdate -Release $script:actualizacionRelease
        Set-ActualizarNota (T 'Esta es una copia del repositorio: se pone al día con git pull y se reinicia cuando cierres los ajustes y no suene nada.')
        $aj.BtnInstalarUpdate.Visibility = 'Collapsed'
        return
    }
    $respuesta = Invoke-SettingsDialog { [Windows.MessageBox]::Show($ajustesVentana,
        (T 'Se descargará el instalador, se comprobará su suma SHA-256 y se abrirá. Read Aloud se cerrará para actualizarse. ¿Seguir?'),
        'Read Aloud', 'YesNo', 'Question') }
    if ($respuesta -ne 'Yes') { return }

    $ajustesVentana.Cursor = 'Wait'
    Set-ActualizarNota (T 'Descargando y verificando el instalador...')
    $ajustesVentana.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Render)
    try {
        $instalador = Save-ReleaseInstaller -Asset $script:actualizacion
        Write-DaemonLog ('Actualizacion: se abre ' + $instalador)
        Start-Process -FilePath $instalador
        Set-ActualizarNota (T 'Instalador abierto. Sigue sus pasos; Read Aloud se cerrará.')
    } catch {
        Set-ActualizarNota ((T 'No se pudo actualizar: ') + $_.Exception.Message)
    } finally {
        $ajustesVentana.Cursor = $null
    }
})

$aj.Restablecer.Add_Click({
    $respuesta = Invoke-SettingsDialog { [Windows.MessageBox]::Show($ajustesVentana,
        (T 'Los ajustes del panel vuelven a los de config\settings.psd1 y el lector se reinicia. ¿Seguir?'),
        'Read Aloud', 'YesNo', 'Question') }
    if ($respuesta -ne 'Yes') { return }
    Remove-Item -LiteralPath $paths.UserSettingsFile -ErrorAction SilentlyContinue
    Restart-Lector
})

$ui.BtnSettings.Add_Click({ Show-SettingsWindow })
Update-SkipLabels
