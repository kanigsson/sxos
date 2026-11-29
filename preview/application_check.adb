with Ada.Command_Line;
with Ada.Directories;
with Ada.Text_IO; use Ada.Text_IO;
with Application;
with Application_Model;
with Card_Model;
with Device_Store;
with Store_Record;
with Card_Reader;
with Bytes;
with Display_Model;
with Gauge_Model;
with Flash_Model;
with Image_Blocks;
with Interfaces;  use Interfaces;
with Power_Model;
with Power_IO;
with Touch_Model;

procedure Application_Check is
   use type Application.Mode;
   Ready    : Boolean;
   Path     : constant String := Ada.Command_Line.Argument (1);
   Scenario : constant String :=
     (if Ada.Command_Line.Argument_Count >= 2
      then Ada.Command_Line.Argument (2)
      else "normal");

   procedure Tick is
   begin
      Power_IO.Pause (20);
      Application.Poll;
   end Tick;

   procedure Tap (X, Y : Natural) is
   begin
      Display_Model.Clear;
      Touch_Model.Data :=
        (0      => Bytes.Byte (X mod 256),
         1      => Bytes.Byte (X / 256),
         2      => Bytes.Byte (Y mod 256),
         3      => Bytes.Byte (Y / 256),
         others => 0);
      Touch_Model.Status := 16#81#;
      Tick;
      Touch_Model.Status := 16#80#;
      Tick;
   end Tap;
   procedure Home is
   begin
      Touch_Model.Status := 16#90#;
      Tick;
      Touch_Model.Status := 16#80#;
      Tick;
   end Home;

   Nested : constant Store_Record.Key := Store_Record.Book_Key ("FICTION/same.txt", 10);
begin
   Image_Blocks.Open (Path);
   Card_Model.Use_Image := True;
   Card_Model.Capacity := Unsigned_64 (Ada.Directories.Size (Path)) / 512;
   Flash_Model.Reset;
   Gauge_Model.Reset;
   Touch_Model.Reset;
   Power_Model.Reset;
   if Scenario = "card-failed" then
      Card_Model.Succeed_On := 5; -- all four startup attempts fail
   elsif Scenario = "mount-failed" then
      Card_Model.Fail_Read := True;
   end if;
   if Scenario = "resume-folder" then
      Power_Model.Wake := Power_Model.Button_Wake;
      declare
         OK : Boolean;
      begin
         Device_Store.Mount (OK);
         pragma Assert (OK);
         Device_Store.Put (Store_Record.Last_Book_Key, (Nested.A, Nested.B, 1, 0), OK);
         pragma Assert (OK);
      end;
   end if;
   Application.Initialize (Ready);
   if not Ready then
      pragma Assert (Scenario in "failed" | "card-failed" | "mount-failed");
      pragma Assert (not Application.Ready);
      Put_Line ("application: startup failure handled (" & Scenario & ")");
      return;
   end if;
   if Scenario in "folders" | "tall-rows" | "resume-folder" then
      if Scenario /= "resume-folder" then
         pragma Assert (Application.Current_Mode = Application.Library and Application.Book_Count = 3);
         Tap (100, 60); -- enter FICTION
         pragma Assert (Application.Book_Count = 2 and Application.Selected_Book = 1);
         Tap (100, 60); -- up entry
         pragma Assert (Application.Book_Count = 3 and Application.Selected_Book = 1);
         if Scenario = "tall-rows" then
            Put_Line ("application: tall-rows passed");
            return;
         end if;
         Tap (100, 60);
         Tap (100, 105); -- select then open its book
         Tap (100, 105);
      end if;
      pragma Assert (Application.Current_Mode = Application.Reading and Card_Reader.Is_Open);
      pragma Assert (Application.Book_Count = 2 and Application.Selected_Book = 2);
      declare
         Saved : Store_Record.Payload;
         Found : Boolean;
      begin
         Device_Store.Lookup (Store_Record.Last_Book_Key, Saved, Found);
         pragma Assert (Found and then Saved (1) = Nested.A and then Saved (2) = Nested.B);
      end;
      Home; -- close into FICTION
      pragma Assert (Application.Current_Mode = Application.Library and Application.Book_Count = 2);
      Home; -- return to the parent, highlighting FICTION
      pragma Assert (Application.Book_Count = 3 and Application.Selected_Book = 1);
      Put_Line ("application: " & Scenario & " passed");
      return;
   end if;
   pragma Assert (Application.Current_Mode = Application.Library);
   if Application.Book_Count = 0 then
      pragma Assert (Application.Selected_Book = 0);
      Application_Model.Right_Down := True;
      for I in 1 .. 3 loop
         Tick;
      end loop;
      Application_Model.Right_Down := False;
      for I in 1 .. 3 loop
         Tick;
      end loop;
      Application_Model.Left_Down := True;
      for I in 1 .. 3 loop
         Tick;
      end loop;
      pragma Assert (Application.Selected_Book = 0);
      Put_Line ("application: empty-library navigation passed");
      return;
   end if;
   pragma Assert (Application.Selected_Book = 1);
   Display_Model.Clear;
   Application_Model.Right_Down := True;
   for I in 1 .. 3 loop
      Tick;
   end loop;
   pragma Assert (Application.Selected_Book = 2);
   Application_Model.Right_Down := False;
   for I in 1 .. 3 loop
      Tick;
   end loop;
   Application_Model.Left_Down := True;
   for I in 1 .. 3 loop
      Tick;
   end loop;
   pragma Assert (Application.Selected_Book = 1);
   Application_Model.Left_Down := False;
   for I in 1 .. 3 loop
      Tick;
   end loop;
   Tap (100, 60);
   pragma
     Assert
       (Application.Current_Mode = Application.Reading
        and then Card_Reader.Is_Open);
   if Scenario = "reload-failed" then
      Tap (400, 400); -- turn a page so there is an unsaved position
      Tap (100, 10);
      Tap (400, 160);
      Tap (400, 270); -- change size without closing the book yet
      Card_Model.Fail_Read := True;
      Tap (240, 740); -- relayout must reopen through the failing card
      Card_Model.Fail_Read := False;
      pragma
        Assert
          (Application.Current_Mode = Application.Library
           and then not Card_Reader.Is_Open);
      Tap (100, 60);
      pragma
        Assert
          (Application.Current_Mode = Application.Reading
           and then Card_Reader.Is_Open);
      Put_Line
        ("application: failed settings reload returns to library and retries");
      return;
   end if;
   Tap (100, 10);
   pragma Assert (Application.Current_Mode = Application.Menu);
   Tap (240, 160);
   pragma Assert (Application.Current_Mode = Application.Contents);
   Tap (100, 100);
   Tap (100, 100);
   pragma
     Assert
       (Application.Current_Mode = Application.Reading
        and then Card_Reader.Chapter = 2);
   Tap (100, 10);
   Tap (400, 160);
   pragma Assert (Application.Current_Mode = Application.Settings);
   Tap (400, 270); -- larger text
   Tap (400, 140); -- second reading face; closes/reopens the book
   Tap (240, 740);
   pragma
     Assert
       (Application.Current_Mode = Application.Reading
        and then Card_Reader.Chapter = 2);
   Home;
   pragma
     Assert
       (Application.Current_Mode = Application.Library
        and then not Card_Reader.Is_Open);

   Power_Model.Default_Down := True;
   for I in 1 .. 3 loop
      Tick;
   end loop;
   Power_IO.Pause (1500);
   Power_Model.Default_Down := False;
   begin
      Tick;
   exception
      when Power_Model.Slept_Event =>
         null;
   end;
   pragma
     Assert
       (Power_Model.Slept = 1
        and then Power_Model.Marks (Power_IO.Off) = 16#4F46_4621#);
   Put_Line
     ("application: startup, navigation, contents, font/size settings, Home and power-off passed");
end Application_Check;
