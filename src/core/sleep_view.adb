with Lockup;
with Text_Raster;

package body Sleep_View
  with SPARK_Mode => On
is
   procedure Draw
     (Fr    : out Mono_Frame.Frame;
      UI    : Truetype.Font;
      Title : String;
      Batt  : Status_Bar.Battery;
      Off   : Boolean := False)
   is
      Mid : constant := Mono_Frame.Height / 2;
   begin
      Mono_Frame.Clear (Fr);
      Status_Bar.Draw (Fr, UI, Title, Batt);
      Lockup.Draw_Centred (Fr, Mid - 40);
      Text_Raster.Draw_Centered
        (Fr, UI, 20, 0, Mono_Frame.Width, Mono_Frame.Height - 60,
         (if Off then "Hold the power button to turn on"
          else "Press the power button to wake"));
   end Draw;
end Sleep_View;
