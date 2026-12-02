with Ada.Calendar;
with Ada.Command_Line;
with Ada.Directories;
with Ada.Strings.Fixed;
with Ada.Strings.Maps.Constants;
with Ada.Text_IO;
with Interfaces;
with Corpus_Images;
with Lw;
with Lw.Cells;
with Lw.Heaps;
with Lw.Images;
with Lw.Images.Round_Trip;

procedure Cells_Round_Trip is

   use type Ada.Calendar.Time;
   use type Ada.Directories.File_Size;
   use type Lw.Images.Status;
   use type Lw.I64;
   use type Lw.U8;
   use type Lw.Bytes;
   use type Lw.U64;
   use Corpus_Images;

   type Store_Access is access Lw.Cells.Store;
   type Words_Access is access Lw.Words;

   type Input is (Corpus, Snippet, Nested, Deviated, Class_Control);

   type Deviation is (Stale_Copy, Stored_Pad, Trailer, Stale_Heap_Length);

   subtype Ledger_Input is Input range Corpus .. Nested;

   Max_Instance_Depth : constant := 8;
   Vins_Tag : constant := 16#5649_4e53#;
   Bdhb_Tag : constant := 16#4244_4862#;
   Fphb_Tag : constant := 16#4650_4862#;
   Heap_Word_Shift : constant := 4;

   Tallies : array (Input) of Lw.Heaps.Tally := [others => Lw.Heaps.Empty_Tally];
   Retried : Natural := 0;

   Cells_Per_Byte_Divisor : constant := 2;
   Spare_Cells : constant := 64;
   Words_Per_Byte_Divisor : constant := 20;
   Spare_Words : constant := 8;
   Deviated_Trailer_Length : constant := 4;
   Deviated_Copy_Shift : constant := 4;
   Class_Extension : constant String := ".lvclass";
   Private_Data_Open : constant String := "<Property Name=""NI.LVClass.FlattenedPrivateDataCTL"" Type=""Bin"">";
   Private_Data_Close : constant String := "</Property>";
   Flattened_First : constant := 16#21#;
   Flattened_Last : constant := 16#60#;
   Flattened_Bits : constant := 6;
   Flattened_Window : constant := 16#3fff#;

   Limit : constant Natural :=
     (if Ada.Command_Line.Argument_Count >= 2 then Natural'Value (Ada.Command_Line.Argument (2)) else Natural'Last);

   Statuses : array (Input, Lw.Images.Status) of Natural := [others => [others => 0]];
   Inputs : array (Input) of Natural := [others => 0];
   Deviations : array (Input, Deviation) of Natural := [others => [others => 0]];
   Skipped : Natural := 0;
   Seen : Natural := 0;
   Shown : Natural := 0;
   Max_Shown : constant := 10;
   Started : constant Ada.Calendar.Time := Ada.Calendar.Clock;

   procedure Add_Tally (Into : in out Lw.Heaps.Tally; From : Lw.Heaps.Tally) is
   begin
      Into.Heaps := Into.Heaps + From.Heaps;
      Into.Nested := Into.Nested + From.Nested;
      Into.Opaque_Bodies := Into.Opaque_Bodies + From.Opaque_Bodies;
      Into.Stored_Lengths := Into.Stored_Lengths + From.Stored_Lengths;
      Into.Records := Into.Records + From.Records;
      Into.Fallbacks := Into.Fallbacks + From.Fallbacks;
      Into.Tails := Into.Tails + From.Tails;
      Into.Tail_Bytes := Into.Tail_Bytes + From.Tail_Bytes;
      Into.Deepest := Lw.U64'Max (Into.Deepest, From.Deepest);
   end Add_Tally;

   procedure Put_Tally (Name : String; T : Lw.Heaps.Tally) is
   begin
      Ada.Text_IO.Put_Line
        ("  " & Name & " heaps" & T.Heaps'Image & " nested" & T.Nested'Image & " opaque_bodies" & T.Opaque_Bodies'Image
         & " stored_lengths" & T.Stored_Lengths'Image & " records" & T.Records'Image & " fallbacks"
         & T.Fallbacks'Image & " tails" & T.Tails'Image & " tail_bytes" & T.Tail_Bytes'Image & " deepest"
         & T.Deepest'Image);
   end Put_Tally;

   function Deviate (File : Lw.Bytes) return Bytes_Access is
      Info : constant Lw.Offset := Word (File, Lw.Images.Info_Offset_At);
      Ends : constant Lw.Offset := Data_End (File);
      Out_Bytes : constant Bytes_Access := new Lw.Bytes (0 .. Ends + File'Length - Info + Deviated_Trailer_Length - 1);
   begin
      Out_Bytes (0 .. Ends - 1) := File (0 .. Ends - 1);
      Out_Bytes (Ends .. Ends + File'Length - Info - 1) := File (Info .. File'Last);
      Out_Bytes (Out_Bytes'Last - Deviated_Trailer_Length + 1 .. Out_Bytes'Last) := [others => 0];
      Set_Word (Out_Bytes.all, Lw.Images.Info_Offset_At, Ends);
      Set_Word (Out_Bytes.all, Lw.Images.Data_Size_At, Ends - Lw.Images.Header_Size);
      if Info = Ends then
         Set_Word
           (Out_Bytes.all,
            Ends + Lw.Images.Creator_At,
            (Word (Out_Bytes.all, Ends + Lw.Images.Creator_At) + Deviated_Copy_Shift) mod 2 ** 32);
      end if;
      for E of Sections_Of (File) loop
         if (E.Tag = Bdhb_Tag or else E.Tag = Fphb_Tag) and then E.Length >= Lw.Images.Word_Size then
            Set_Word
              (Out_Bytes.all,
               E.Sec_At + Lw.Images.Word_Size,
               (Word (Out_Bytes.all, E.Sec_At + Lw.Images.Word_Size) + Heap_Word_Shift) mod 2 ** 32);
            exit;
         end if;
      end loop;
      return Out_Bytes;
   end Deviate;

   function Private_Data_Control (Xml : String) return Bytes_Access is
      use Interfaces;
      Open : constant Natural := Ada.Strings.Fixed.Index (Xml, Private_Data_Open);
      From : Natural;
      To : Natural;
      Decoded : constant Bytes_Access := new Lw.Bytes (0 .. Lw.Offset (Xml'Length));
      Length : Lw.Offset := 0;
      Acc : Unsigned_32 := 0;
      Bits : Natural := 0;
      I : Natural;
      Unit : Unsigned_32;
   begin
      if Open = 0 then
         return null;
      end if;
      From := Open + Private_Data_Open'Length;
      To := Ada.Strings.Fixed.Index (Xml, Private_Data_Close, From);
      if To = 0 then
         return null;
      end if;
      I := From;
      while I < To loop
         Unit := Character'Pos (Xml (I));
         if Xml (I) = '&' then
            declare
               Semi : constant Natural := Ada.Strings.Fixed.Index (Xml, ";", I);
               Name : constant String := Xml (I + 1 .. Semi - 1);
            begin
               if Name = "amp" then
                  Unit := Character'Pos ('&');
               elsif Name = "lt" then
                  Unit := Character'Pos ('<');
               elsif Name = "gt" then
                  Unit := Character'Pos ('>');
               elsif Name = "quot" then
                  Unit := Character'Pos ('"');
               elsif Name = "apos" then
                  Unit := Character'Pos (''');
               elsif Name'Length >= 2 and then Name (Name'First) = '#' then
                  if Name (Name'First + 1) in 'x' | 'X' then
                     Unit := Unsigned_32'Value ("16#" & Name (Name'First + 2 .. Name'Last) & "#");
                  else
                     Unit := Unsigned_32'Value (Name (Name'First + 1 .. Name'Last));
                  end if;
               else
                  return null;
               end if;
               I := Semi;
            end;
         end if;
         if Unit in Flattened_First .. Flattened_Last then
            Acc := (Shift_Left (Acc, Flattened_Bits) or (Unit - Flattened_First)) and Flattened_Window;
            Bits := Bits + Flattened_Bits;
            if Bits >= 8 then
               Bits := Bits - 8;
               Decoded (Length) := Lw.U8 (Shift_Right (Acc, Bits) and 16#ff#);
               Length := Length + 1;
            end if;
         end if;
         I := I + 1;
      end loop;
      for At_Offset in 0 .. Length - 4 loop
         if (for all T in Lw.Offset range 0 .. 3 => Decoded (At_Offset + T) = Lw.Images.Magic (T)) then
            declare
               Control : constant Bytes_Access := new Lw.Bytes (0 .. Length - At_Offset - 1);
            begin
               for T in Control'Range loop
                  Control (T) := Decoded (At_Offset + T);
               end loop;
               return Control;
            end;
         end if;
      end loop;
      return null;
   end Private_Data_Control;

   procedure Count_Deviations (From : Input; S : Lw.Cells.Store; Root : Lw.Position) is
      use Lw.Cells;
      use Lw.Images;
      function Part_Cell (P : Image_Part) return Cell is (S (Lw.Cells.First (S (Root)) + Image_Part'Pos (P)));
   begin
      if Kind_Of (Part_Cell (Info_Header)) /= List then
         Deviations (From, Stale_Copy) := Deviations (From, Stale_Copy) + 1;
      end if;
      if Kind_Of (Part_Cell (Info_Pad)) /= List then
         Deviations (From, Stored_Pad) := Deviations (From, Stored_Pad) + 1;
      end if;
      if Kind_Of (Part_Cell (Trailer)) /= List then
         Deviations (From, Trailer) := Deviations (From, Trailer) + 1;
      end if;
   end Count_Deviations;

   function Try (File : Lw.Bytes; Path : String; From : Input) return Boolean is
      Length : constant Lw.Offset := File'Length;
      Pool : constant Bytes_Access := new Lw.Bytes (0 .. Length);
      Order : constant Words_Access := new Lw.Words (0 .. Length / Words_Per_Byte_Divisor + Spare_Words);
      Sec_Rels : constant Words_Access := new Lw.Words (Order'Range);
      Name_Offsets : constant Words_Access := new Lw.Words (Order'Range);
      Scratch : constant Bytes_Access := new Lw.Bytes (0 .. Length - 1);
      Again : constant Bytes_Access := new Lw.Bytes (0 .. Length - 1);
      Cell_Count : Lw.Offset;
      Byte_Count : Lw.Offset;
      Root : Lw.Position;
      Result : Lw.Images.Status;
      Emitted : Lw.Images.Status;
      Counts : Lw.Heaps.Tally;
      Cells : Lw.Offset := Length / Cells_Per_Byte_Divisor + Spare_Cells;
   begin
      Inputs (From) := Inputs (From) + 1;
      for Attempt in 1 .. 2 loop
         declare
            S : constant Store_Access := new Lw.Cells.Store (0 .. Cells - 1);
            Kids : constant Store_Access := new Lw.Cells.Store (0 .. Cells - 1);
         begin
            Counts := Lw.Heaps.Empty_Tally;
            Lw.Images.Round_Trip
              (File,
               S.all,
               Cell_Count,
               Pool.all,
               Byte_Count,
               Order.all,
               Sec_Rels.all,
               Name_Offsets.all,
               Kids.all,
               Counts,
               Scratch.all,
               Root,
               Result,
               Again.all,
               Emitted);
            if Result = Lw.Images.Ok then
               Count_Deviations (From, S.all, Root);
            end if;
         end;
         exit when Result /= Lw.Images.Malformed or else Attempt = 2;
         Retried := Retried + 1;
         Cells := 2 * Length + Spare_Cells;
      end loop;
      if Result = Lw.Images.Ok and then (Emitted /= Lw.Images.Ok or else Again.all /= File) then
         Ada.Text_IO.Put_Line ("ROUND TRIP DIFFERS " & Path);
         Result := Lw.Images.Not_Reproduced;
      end if;
      Statuses (From, Result) := Statuses (From, Result) + 1;
      if Result = Lw.Images.Ok then
         Add_Tally (Tallies (From), Counts);
         if Counts.Stored_Lengths /= 0 then
            Deviations (From, Stale_Heap_Length) := Deviations (From, Stale_Heap_Length) + 1;
         end if;
      elsif Shown < Max_Shown then
         Shown := Shown + 1;
         Ada.Text_IO.Put_Line (Input'Image (From) & " " & Lw.Images.Status'Image (Result) & " " & Path);
      end if;
      return Result = Lw.Images.Ok;
   end Try;

   procedure Process (Image : Lw.Bytes; Path : String; From : Ledger_Input; Depth : Natural) is
      Inflated : constant Bytes_Access := Inflate (Image);
   begin
      if not Try (Inflated.all, Path, From) then
         return;
      end if;
      if Depth < Max_Instance_Depth then
         for E of Sections_Of (Inflated.all) loop
            if E.Tag = Vins_Tag then
               declare
                  Copy : constant Bytes_Access :=
                    Rebased (Inflated (E.Sec_At + Lw.Images.Word_Size .. E.Sec_At + Lw.Images.Word_Size + E.Length - 1));
               begin
                  if Is_Container (Copy.all) then
                     Process (Copy.all, Path, Nested, Depth + 1);
                  end if;
               end;
            end if;
         end loop;
      end if;
      if From /= Nested then
         declare
            Variant : constant Bytes_Access := Deviate (Inflated.all);
         begin
            if Try (Variant.all, Path, Deviated) then
               null;
            end if;
         end;
      end if;
   end Process;

   function Ends_With (Path : String; Suffix : String) return Boolean is
     (Path'Length >= Suffix'Length
      and then Ada.Strings.Fixed.Translate
                 (Path (Path'Last - Suffix'Length + 1 .. Path'Last), Ada.Strings.Maps.Constants.Lower_Case_Map)
               = Suffix);

   function To_String (Data : Lw.Bytes) return String is
      Text : String (1 .. Natural (Data'Length));
   begin
      for I in Text'Range loop
         Text (I) := Character'Val (Data (Data'First + Lw.Offset (I - 1)));
      end loop;
      return Text;
   end To_String;

   List : Ada.Text_IO.File_Type;

begin
   Ada.Text_IO.Open (List, Ada.Text_IO.In_File, Ada.Command_Line.Argument (1));
   while Seen < Limit and then not Ada.Text_IO.End_Of_File (List) loop
      declare
         Path : constant String := Ada.Text_IO.Get_Line (List);
         File : Bytes_Access;
      begin
         if Ada.Directories.Size (Path) = 0 then
            Skipped := Skipped + 1;
         else
            File := Load (Path);
            if Is_Container (File.all) then
               Seen := Seen + 1;
               Process (File.all, Path, Corpus, 0);
            elsif Snippet_Payload (File.all) /= null then
               Seen := Seen + 1;
               Process (Snippet_Payload (File.all).all, Path, Snippet, 0);
            elsif Ends_With (Path, Class_Extension) then
               declare
                  Control : constant Bytes_Access := Private_Data_Control (To_String (File.all));
               begin
                  if Control /= null and then Is_Container (Control.all) then
                     if Try (Inflate (Control.all).all, Path, Class_Control) then
                        null;
                     end if;
                  else
                     Skipped := Skipped + 1;
                  end if;
               end;
            else
               Skipped := Skipped + 1;
            end if;
         end if;
      end;
   end loop;
   Ada.Text_IO.Close (List);
   Ada.Text_IO.Put_Line ("skipped (not RSRC, no private data control)" & Skipped'Image);
   for From in Input loop
      Ada.Text_IO.Put (Input'Image (From) & " inputs" & Inputs (From)'Image);
      for Status in Lw.Images.Status loop
         if Statuses (From, Status) /= 0 then
            Ada.Text_IO.Put (" " & Lw.Images.Status'Image (Status) & Statuses (From, Status)'Image);
         end if;
      end loop;
      for D in Deviation loop
         Ada.Text_IO.Put (" " & Deviation'Image (D) & Deviations (From, D)'Image);
      end loop;
      Ada.Text_IO.New_Line;
      Put_Tally (Input'Image (From), Tallies (From));
   end loop;
   declare
      Ledger : Lw.Heaps.Tally := Lw.Heaps.Empty_Tally;
   begin
      for From in Ledger_Input loop
         Add_Tally (Ledger, Tallies (From));
      end loop;
      Put_Tally ("CORPUS+SNIPPET+NESTED", Ledger);
   end;
   Ada.Text_IO.Put_Line ("images kept as stored (layout not canonical)" & Not_Inflated'Image);
   Ada.Text_IO.Put_Line ("retried with more cells" & Retried'Image);
   Ada.Text_IO.Put_Line ("seconds" & Duration'Image (Ada.Calendar.Clock - Started));
end Cells_Round_Trip;
