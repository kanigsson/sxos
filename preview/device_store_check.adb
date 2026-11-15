with Ada.Text_IO; use Ada.Text_IO;
with Device_Store;
with Flash_Model;
with Store_Record;
with Interfaces; use Interfaces;

procedure Device_Store_Check is
   use type Store_Record.Payload;
   OK, Found : Boolean;
   Value : Store_Record.Payload;
   Key : constant Store_Record.Key := Store_Record.Book_Key ("fixture.epub", 123);
   Old : constant Store_Record.Payload := (1, 2, 3, 4);
   New_Value : constant Store_Record.Payload := (5, 6, 7, 8);
begin
   Flash_Model.Reset;
   Device_Store.Mount (OK);
   pragma Assert (OK);
   Device_Store.Put (Key, Old, OK);
   pragma Assert (OK);
   Device_Store.Mount (OK);
   pragma Assert (OK);
   Device_Store.Lookup (Key, Value, Found);
   pragma Assert (Found and then Value = Old);

   --  Interrupt each operation of an append at the ROM-call boundary.
   --  A failed program may have written a prefix in the NOR model.
   for Cut in 1 .. 8 loop
      Flash_Model.Reset;
      Device_Store.Mount (OK);
      pragma Assert (OK);
      Device_Store.Put (Key, Old, OK);
      pragma Assert (OK);
      Flash_Model.Calls := 0;
      Flash_Model.Fail_At := Cut;
      Device_Store.Put (Key, New_Value, OK);
      Flash_Model.Fail_At := Natural'Last;
      Device_Store.Mount (OK);
      pragma Assert (OK);
      Device_Store.Lookup (Key, Value, Found);
      pragma Assert (Found and then (Value = Old or Value = New_Value));
   end loop;
   Put_Line ("device store: actual flash wrapper, remount and partial append failures passed");
end Device_Store_Check;
