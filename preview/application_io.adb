with Ada.Text_IO;
with Application_Model;
package body Application_IO with SPARK_Mode => Off is
   procedure Configure_Buttons is null;
   function Down (Which : Button) return Boolean is
   begin
      return (if Which = Left then Application_Model.Left_Down else Application_Model.Right_Down);
   end Down;
   function Heap_Free return Natural is
   begin
      return 8 * 1024 * 1024;
   end Heap_Free;
   procedure Put (Value : String) is
   begin
      if Application_Model.Log_Enabled then Ada.Text_IO.Put (Value); end if;
   end Put;
   procedure Put (Value : Integer) is
   begin
      if Application_Model.Log_Enabled then Ada.Text_IO.Put (Value'Image); end if;
   end Put;
   procedure Put_Line (Value : String) is
   begin
      if Application_Model.Log_Enabled then Ada.Text_IO.Put_Line (Value); end if;
   end Put_Line;
end Application_IO;
