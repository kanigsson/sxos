--  Hardware entry point; the application can also be polled by native tests.
with System.BB.CPU_Primitives.Multiprocessors;
with Application;
with Power_IO;

pragma Unreferenced (System.BB.CPU_Primitives.Multiprocessors);

procedure Main is
   Ready : Boolean;
begin
   Application.Initialize (Ready);
   if not Ready then
      loop
         Power_IO.Pause (60_000);
      end loop;
   end if;
   loop
      Power_IO.Pause (20);
      Application.Poll;
   end loop;
end Main;
