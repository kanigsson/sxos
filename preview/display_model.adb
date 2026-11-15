with Ada.Containers.Vectors;

package body Display_Model is
   use type Byte;
   package Byte_Vectors is new Ada.Containers.Vectors (Natural, Byte);
   type Command_Event is record
      Code : Byte;
      Data : Byte_Vectors.Vector;
      Selections : Natural := 0;
   end record;
   package Event_Vectors is new Ada.Containers.Vectors (Positive, Command_Event);
   Events : Event_Vectors.Vector;
   Controller : Byte := 16#68#;
   procedure Set_Variant (Value : Byte) is
   begin
      Controller := Value;
   end Set_Variant;
   function Variant return Byte is (Controller);
   procedure Clear is
   begin
      Events.Clear;
   end Clear;
   procedure Command (Code : Byte) is
      E : Command_Event;
   begin
      E.Code := Code;
      Events.Append (E);
   end Command;
   procedure Data (Value : Byte) is
   begin
      Events (Events.Last_Index).Data.Append (Value);
   end Data;
   procedure Select_Data is
   begin
      Events (Events.Last_Index).Selections :=
        Events (Events.Last_Index).Selections + 1;
   end Select_Data;
   function Count return Natural is (Natural (Events.Length));
   function Code (Event : Positive) return Byte is (Events (Event).Code);
   function Length (Event : Positive) return Natural is
     (Natural (Events (Event).Data.Length));
   function Element (Event : Positive; Offset : Natural) return Byte is
     (Events (Event).Data (Offset));
   function Selections (Event : Positive) return Natural is
     (Events (Event).Selections);
end Display_Model;
