with Ada.Command_Line;      use Ada.Command_Line;
with Ada.Containers.Indefinite_Vectors;
with Ada.Directories;       use Ada.Directories;
with Ada.Streams;           use Ada.Streams;
with Ada.Streams.Stream_IO;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;           use Ada.Text_IO;
with Ada.Unchecked_Deallocation;
with Ada.Calendar;          use Ada.Calendar;
with Interfaces.C;          use Interfaces.C;
with System;
with Lw;                    use Lw;
with Lw.Rows;               use Lw.Rows;
with Law_Kit;               use Law_Kit;
with Stored_Laws;

procedure Laws_Main is

   Exit_Violated : constant := 1;
   Exit_Usage    : constant := 2;
   Max_Depth     : constant := 8;

   package Path_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, String);
   package Path_Sorting is new Path_Vectors.Generic_Sorting;

   function Parse (Bytes : System.Address; Len : size_t; Out_Doc : access Doc) return Status with
     Import, Convention => C, External_Name => "lw_parse";

   function Open (D : Doc; Section : unsigned; Inner : access Doc) return Status with
     Import, Convention => C, External_Name => "lw_open";

   procedure Release (D : Doc) with
     Import, Convention => C, External_Name => "lw_release";

   function Abi return unsigned with
     Import, Convention => C, External_Name => "lw_abi";

   Header_Abi : constant := 23;

   package Sections is new Rows_Of (Section_Row, T_Section);

   All_Laws : constant Law_List_Ref := Stored_Laws.All_Laws;
   Selected : array (All_Laws'Range) of Boolean := [others => False];
   Paths    : Path_Vectors.Vector;
   Documents, Nested_Documents : U64 := 0;
   Measure  : Boolean := False;
   Needed   : array (Table_Id) of Boolean := [others => False];

   procedure Collect (Dir : String) is
      Search : Search_Type;
      Item   : Directory_Entry_Type;
   begin
      Start_Search (Search, Dir, "", [Ordinary_File => True, Directory => True, Special_File => False]);
      while More_Entries (Search) loop
         Get_Next_Entry (Search, Item);
         declare
            Name : constant String := Simple_Name (Item);
            Path : constant String := Dir & "/" & Name;
         begin
            if Kind (Item) = Directory then
               if Name /= "." and then Name /= ".." and then Name /= ".git" then
                  Collect (Path);
               end if;
            else
               Paths.Append (Path);
            end if;
         end;
      end loop;
      End_Search (Search);
   end Collect;

   procedure Check_Document (D : Doc; Path : String; File : Natural; Depth : Natural) is
      N : U32;
   begin
      Documents := Documents + 1;
      if Depth > 0 then
         Nested_Documents := Nested_Documents + 1;
      end if;
      for T in Table_Id loop
         if Needed (T) then
            Table_Rows (T) := Table_Rows (T) + U64 (Count_Of (D, T));
         end if;
      end loop;
      for K in All_Laws'Range loop
         if Selected (K) and then All_Laws (K).Check /= null then
            declare
               C : Context := (Document => D, Path => To_Unbounded_String (Path), Law => K, Violated => False, File => File);
            begin
               All_Laws (K).Check (C);
               States (K).Documents := States (K).Documents + 1;
               if C.Violated then
                  States (K).Violating := States (K).Violating + 1;
               end if;
            end;
         end if;
      end loop;
      if Depth >= Max_Depth then
         return;
      end if;
      declare
         Ctx : constant Context := (Document => D, others => <>);
         S   : constant Sections.Row_Access := Sections.Get (Ctx, N);
      begin
         for K in 0 .. Row_Index'Base (N) - 1 loop
            if S (K).Body_Table = Code (T_File) then
               declare
                  Inner : aliased Doc := No_Doc;
               begin
                  if Open (D, unsigned (K), Inner'Access) = Ok then
                     Check_Document (Inner, Path & "#" & Fourcc_Text (S (K).Tag) & ":" & Img (S (K).Id), File, Depth + 1);
                  end if;
               end;
            end if;
         end loop;
      end;
   end Check_Document;

   type Buffer_Access is access Stream_Element_Array;

   procedure Free is new Ada.Unchecked_Deallocation (Stream_Element_Array, Buffer_Access);

   procedure Check_File (Path : String; File : Natural) is
      package IO renames Ada.Streams.Stream_IO;
      F : IO.File_Type;
   begin
      IO.Open (F, IO.In_File, Path);
      declare
         Len    : constant Stream_Element_Offset := Stream_Element_Offset (IO.Size (F));
         Buffer : Buffer_Access := new Stream_Element_Array (1 .. Stream_Element_Offset'Max (Len, 1));
         Last   : Stream_Element_Offset;
         D      : aliased Doc := No_Doc;
         Result : Status;
      begin
         IO.Read (F, Buffer (1 .. Len), Last);
         IO.Close (F);
         Result := Parse (Buffer.all'Address, size_t (Last), D'Access);
         Free (Buffer);
         for K in All_Laws'Range loop
            if Selected (K) and then All_Laws (K).On_File /= null then
               declare
                  C : Context := (Document => No_Doc, Path => To_Unbounded_String (Path), Law => K, Violated => False, File => File);
               begin
                  All_Laws (K).On_File (C, Result);
                  States (K).Documents := States (K).Documents + 1;
               end;
            end if;
         end loop;
         if Result = Ok then
            Check_Document (D, Path, File, 0);
            Release (D);
         end if;
      end;
   end Check_File;

   function Pinned (L : Law; Key : String) return U64 is
      Pins : constant String := L.Pins.all;
      At_K : Natural := Pins'First;
   begin
      while At_K <= Pins'Last loop
         declare
            Stop  : Natural := Ada.Strings.Fixed.Index (Pins (At_K .. Pins'Last), ";");
            Equal : Natural;
         begin
            if Stop = 0 then
               Stop := Pins'Last + 1;
            end if;
            Equal := Ada.Strings.Fixed.Index (Pins (At_K .. Stop - 1), "=", Ada.Strings.Backward);
            if Equal /= 0 and then Pins (At_K .. Equal - 1) = Key then
               return U64'Value (Pins (Equal + 1 .. Stop - 1));
            end if;
            At_K := Stop + 1;
         end;
      end loop;
      return 0;
   end Pinned;

   function Pins_Match (C : in out Context; L : Law) return Boolean is
      use Tally_Maps;
      Ok_All : Boolean := True;
      Pins   : constant String := L.Pins.all;
      At_K   : Natural := Pins'First;
   begin
      for P in States (C.Law).Tallies.Iterate loop
         declare
            Key  : constant String := Key_Text (L, Tally_Maps.Key (P));
            Want : constant U64 := Pinned (L, Key);
         begin
            if Want /= Element (P) then
               Fail_Census (C, Key & ": pinned " & Img (Want) & ", measured " & Img (Element (P)));
               Ok_All := False;
            end if;
         end;
      end loop;
      while At_K <= Pins'Last loop
         declare
            Stop  : Natural := Ada.Strings.Fixed.Index (Pins (At_K .. Pins'Last), ";");
            Equal : Natural;
            Seen  : Boolean := False;
         begin
            if Stop = 0 then
               Stop := Pins'Last + 1;
            end if;
            Equal := Ada.Strings.Fixed.Index (Pins (At_K .. Stop - 1), "=", Ada.Strings.Backward);
            for P in States (C.Law).Tallies.Iterate loop
               Seen := Seen or else Key_Text (L, Tally_Maps.Key (P)) = Pins (At_K .. Equal - 1);
            end loop;
            if not Seen and then U64'Value (Pins (Equal + 1 .. Stop - 1)) /= 0 then
               Fail_Census (C, Pins (At_K .. Equal - 1) & ": pinned " & Pins (Equal + 1 .. Stop - 1) & ", measured 0");
               Ok_All := False;
            end if;
            At_K := Stop + 1;
         end;
      end loop;
      return Ok_All;
   end Pins_Match;

   function Inapplicable (L : Law; Empty : out Table_Id) return Boolean is
   begin
      Empty := T_File;
      if L.On_File /= null then
         return False;
      end if;
      for T of L.Needs.all loop
         if (if Layer_Of (T) = Catalogue then Count_Of (No_Doc, T) = 0 else Table_Rows (T) = 0) then
            Empty := T;
            return True;
         end if;
      end loop;
      return False;
   end Inapplicable;

   procedure List is
      Names : constant String := Stored_Laws.Zig_Only;
      From  : Natural := Names'First;
   begin
      for L of All_Laws.all loop
         Put_Line (L.Name.all & " " & L.Statement.all);
         if L.Reason /= null then
            Put_Line (L.Name.all & " stated: " & Img (L.Expect_Documents) & " documents, " & Img (L.Expect_Violations) &
                        " violations: " & L.Reason.all);
         end if;
      end loop;
      while From <= Names'Last loop
         declare
            Stop : Natural := Ada.Strings.Fixed.Index (Names (From .. Names'Last), " ");
         begin
            if Stop = 0 then
               Stop := Names'Last + 1;
            end if;
            Put_Line (Names (From .. Stop - 1) & " not implemented here: it reads tables this library leaves empty");
            From := Stop + 1;
         end;
      end loop;
   end List;

   procedure Print_Measured (L : Law) is
      First : Boolean := True;
   begin
      Put ("    pins: """);
      for K in All_Laws'Range loop
         if All_Laws (K).Name = L.Name then
            for P in States (K).Tallies.Iterate loop
               Put ((if First then "" else ";") & Key_Text (L, Tally_Maps.Key (P)) & "=" & Img (Tally_Maps.Element (P)));
               First := False;
            end loop;
         end if;
      end loop;
      Put_Line ("""");
   end Print_Measured;

   Root    : Unbounded_String;
   Any     : Boolean := False;
   K       : Positive := 1;
   Failed  : Boolean := False;
   Applicable, Not_Applicable : Natural := 0;
   Started : constant Time := Clock;
begin
   if Abi /= Header_Abi then
      Put_Line (Standard_Error, "the library is ABI" & unsigned'Image (Abi) & ", these laws" & Header_Abi'Image);
      Set_Exit_Status (Exit_Usage);
      return;
   end if;
   Laws := All_Laws;
   States := new State_List (All_Laws'Range);
   while K <= Argument_Count loop
      declare
         Arg : constant String := Argument (K);
      begin
         if Arg = "--list" then
            List;
            return;
         elsif Arg = "--measure" then
            Measure := True;
         elsif Arg = "--law" and then K < Argument_Count then
            K := K + 1;
            declare
               Found : Boolean := False;
            begin
               for J in All_Laws'Range loop
                  if All_Laws (J).Name.all = Argument (K) then
                     Selected (J) := True;
                     Found := True;
                  end if;
               end loop;
               if not Found then
                  Put_Line (Standard_Error, "no law " & Argument (K));
                  Set_Exit_Status (Exit_Usage);
                  return;
               end if;
            end;
            Any := True;
         elsif Arg = "--show" and then K < Argument_Count then
            K := K + 1;
            Shown_Limit := Natural'Value (Argument (K));
         elsif Arg = "--file" and then K < Argument_Count then
            K := K + 1;
            Root := To_Unbounded_String (Argument (K));
            Pinned_Run := False;
         elsif Arg'Length > 0 and then Arg (Arg'First) /= '-' and then Ada.Strings.Unbounded.Length (Root) = 0 then
            Root := To_Unbounded_String (Arg);
         else
            Put_Line (Standard_Error, "usage: laws [--law NAME]... [--measure] [--show N] CORPUS_DIR | laws --file PATH | laws --list");
            Set_Exit_Status (Exit_Usage);
            return;
         end if;
      end;
      K := K + 1;
   end loop;
   if Ada.Strings.Unbounded.Length (Root) = 0 then
      Put_Line (Standard_Error, "usage: laws [--law NAME]... [--measure] [--show N] CORPUS_DIR | laws --file PATH | laws --list");
      Set_Exit_Status (Exit_Usage);
      return;
   end if;
   if not Any then
      Selected := [others => True];
   end if;
   for J in All_Laws'Range loop
      if Selected (J) then
         for T of All_Laws (J).Needs.all loop
            Needed (T) := Layer_Of (T) /= Catalogue;
         end loop;
      end if;
   end loop;
   if Pinned_Run then
      Collect (To_String (Root));
      Path_Sorting.Sort (Paths);
   else
      Paths.Append (To_String (Root));
   end if;
   for J in Paths.First_Index .. Paths.Last_Index loop
      Check_File (Paths (J), J - Paths.First_Index);
   end loop;
   for J in All_Laws'Range loop
      if Selected (J) then
         declare
            L     : constant Law := All_Laws (J);
            Empty : Table_Id;
         begin
            if Inapplicable (L, Empty) then
               Put_Line ("n/a   " & L.Name.all & " no document of this run has a row of " & Table_Name (Empty));
               Not_Applicable := Not_Applicable + 1;
            else
               Applicable := Applicable + 1;
               declare
                  C         : Context := (Document => No_Doc, Path => To_Unbounded_String ("(corpus)"), Law => J, Violated => False, File => 0);
                  St        : State renames States (J);
                  Ok_Counts : Boolean;
                  Ok_Census : Boolean := True;
               begin
                  if L.Finish /= null then
                     L.Finish (C);
                  end if;
                  Ok_Counts := (if Pinned_Run then St.Violating = L.Expect_Documents and then St.Violations = L.Expect_Violations
                                else St.Violations = 0);
                  if L.Pins /= null and then Pinned_Run then
                     declare
                        Violations : constant U64 := St.Violations;
                        Violating  : constant U64 := St.Violating;
                     begin
                        Ok_Census := Pins_Match (C, L);
                        St.Violations := Violations;
                        St.Violating := Violating;
                     end;
                  end if;
                  Put ((if Ok_Counts and Ok_Census then "ok   " else "FAIL ") & " " & L.Name.all & " documents " & Img (St.Documents) &
                         " violating " & Img (St.Violating) & " violations " & Img (St.Violations));
                  if L.Reason /= null then
                     Put ("  stated " & Img (L.Expect_Documents) & "/" & Img (L.Expect_Violations) & ": " & L.Reason.all);
                  end if;
                  if L.Pins /= null then
                     Put ("  census of " & Img (U64 (St.Tallies.Length)) & " keys" &
                            (if not Ok_Census then " differing from the pins"
                             elsif Pinned_Run then " as pinned"
                             else ", not compared outside a corpus run"));
                  end if;
                  New_Line;
                  for E of St.Examples loop
                     Put_Line ("        " & E);
                  end loop;
                  if Measure and then L.Pins /= null then
                     Print_Measured (L);
                  end if;
                  Failed := Failed or else not (Ok_Counts and Ok_Census);
               end;
            end if;
         end;
      end if;
   end loop;
   Put_Line ("laws " & Img (U64 (Applicable)) & " applicable, " & Img (U64 (Not_Applicable)) & " not applicable; files " &
               Img (U64 (Paths.Length)) & ", documents " & Img (Documents) & " (nested " & Img (Nested_Documents) & ")");
   Put_Line ("wall" & Duration'Image (Clock - Started) & " s");
   if Failed then
      Set_Exit_Status (Exit_Violated);
   end if;
end Laws_Main;
