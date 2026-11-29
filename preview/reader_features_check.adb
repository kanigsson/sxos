with Ada.Text_IO;
with Xhtml_Text;

procedure Reader_Features_Check is
   procedure Check_Image_Text is
      Tag : constant String := "<img height='2' width='10' src='a.pgm'/>";
      Expected : constant String := Xhtml_Text.Image_Mark & "2 10 a.pgm";
      Text : String (1 .. Expected'Length);
      Last : Natural;
   begin
      Xhtml_Text.Convert (Tag, Text, Last);
      pragma Assert (Text (1 .. Last) = Expected);
   end Check_Image_Text;
begin
   Check_Image_Text;
   Ada.Text_IO.Put_Line ("reader feature boundaries passed");
end Reader_Features_Check;
