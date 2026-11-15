--  Owns immutable pattern tries. A copied handle may be retained in layout
--  geometry; releasing its storage makes every copy inert. Recycled slots
--  have fresh generations, so stale handles cannot name a newer trie.
package Hyphenation.Storage
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is
   type Handle is private;
   No_Patterns : constant Handle;

   function Valid (H : Handle) return Boolean with Global => State;

   procedure Create
     (Text : String; Left, Right : Positive; H : out Handle; Ok : out Boolean)
     with Global => (In_Out => State),
          Pre => Text'Last < Positive'Last,
          Post => (if Ok then Valid (H) else H = No_Patterns);

   --  Missing or stale patterns produce no optional word breaks.
   procedure Hyphenate
     (H : Handle; Word : Code_Array; Breaks : out Break_Array)
     with Global => State,
          Always_Terminates,
          Pre => Word'First = 1 and then Word'Length <= Max_Word
            and then Breaks'First = 1 and then Breaks'Last = Word'Last;

   procedure Release (H : in out Handle)
     with Global => (In_Out => State),
          Post => H = No_Patterns and then not Valid (H'Old);
private
   type Handle is record
      Slot : Natural := 0;
      Generation : Interfaces.Unsigned_64 := 0;
   end record;
   No_Patterns : constant Handle := (0, 0);
end Hyphenation.Storage;
