package body Lw.Texts is

   use Lw.Octets;

   Path_Magic : constant array (Offset range 0 .. 3) of U8 :=
     [Character'Pos ('P'), Character'Pos ('T'), Character'Pos ('H'), Character'Pos ('0')];

   procedure Put (Strings : in out Bytes; Used : in out Offset; Value : U8) with
     Pre  => Used < Max_Offset,
     Post => Used = Used'Old + 1
   is
   begin
      if Used < Strings'Length then
         Strings (Used) := Value;
      end if;
      Used := Used + 1;
   end Put;

   procedure Put_Run (A : Bytes; From : Offset; Count : Offset; Strings : in out Bytes; Used : in out Offset) with
     Pre  => Fits (A, From, Count) and then Used <= Max_Offset - Count,
     Post => Used = Used'Old + Count
   is
   begin
      if Used <= Strings'Length and then Count <= Strings'Length - Used then
         Copy (A, From, Strings, Used, Count);
      end if;
      Used := Used + Count;
   end Put_Run;

   procedure Put_Bytes (A : Bytes; From : Offset; Count : Offset; Strings : in out Bytes; Used : in out Offset) is
   begin
      Put_Run (A, From, Count, Strings, Used);
   end Put_Bytes;

   procedure Put_Printable
     (A : Bytes; From : Offset; Count : Offset; Strings : in out Bytes; Used : in out Offset; Length : out Offset)
   is
      Start : constant Offset := Used;
   begin
      for I in From .. From + Count - 1 loop
         pragma Loop_Invariant (Used >= Start and then Used - Start <= I - From);
         if Is_Printable (A (I)) then
            Put (Strings, Used, A (I));
         end if;
      end loop;
      Length := Used - Start;
   end Put_Printable;

   procedure Put_Text
     (A       : Bytes;
      From    : Offset;
      Count   : Offset;
      Strings : in out Bytes;
      Used    : in out Offset;
      Found   : out Boolean;
      Length  : out Offset)
   is
      Start   : constant Offset := Used;
      Finish  : constant Offset := From + Count;
      Returns : Boolean := False;
      I       : Offset := From;
      Value   : U8;
   begin
      Found := False;
      Length := 0;
      if Count = 0 then
         return;
      end if;
      for J in From .. Finish - 1 loop
         Value := A (J);
         if Value = Carriage_Return then
            Returns := True;
         elsif (Value < Printable_First and then Value /= Tab and then Value /= Line_Feed)
           or else Value >= Printable_End
         then
            return;
         end if;
      end loop;
      Found := True;
      if not Returns then
         Put_Bytes (A, From, Count, Strings, Used);
         Length := Count;
         return;
      end if;
      while I < Finish loop
         pragma Loop_Invariant (I >= From);
         pragma Loop_Invariant (Used >= Start and then Used - Start <= I - From);
         pragma Loop_Variant (Increases => I);
         if A (I) = Carriage_Return and then I + 1 < Finish and then A (I + 1) = Line_Feed then
            I := I + 1;
         end if;
         Put (Strings, Used, (if A (I) = Carriage_Return then Line_Feed else A (I)));
         I := I + 1;
      end loop;
      Length := Used - Start;
   end Put_Text;

   function Count_Description (A : Bytes; From : Offset; Count : Offset) return Offset with
     Pre  => Fits (A, From, Count),
     Post => Count_Description'Result <= Count
   is
      Total : Offset := 0;
   begin
      for I in From .. From + Count - 1 loop
         pragma Loop_Invariant (Total <= I - From);
         if Is_Description_Byte (A (I)) then
            Total := Total + 1;
         end if;
      end loop;
      return Total;
   end Count_Description;

   function All_Description (A : Bytes; From : Offset; Count : Offset) return Boolean with
     Pre => Fits (A, From, Count)
   is
   begin
      for I in From .. From + Count - 1 loop
         if not Is_Description_Byte (A (I)) then
            return False;
         end if;
      end loop;
      return True;
   end All_Description;

   procedure Put_Trimmed
     (A : Bytes; From : Offset; Count : Offset; Strings : in out Bytes; Used : in out Offset; Length : out Offset)
   with
     Pre  => Fits (A, From, Count) and then Used <= Max_Used and then Count <= Max_Used,
     Post => Length <= Count and then Used = Used'Old + Length
   is
      Start   : constant Offset := Used;
      Kept    : Offset := Used;
      Leading : Boolean := True;
      Value   : U8;
   begin
      for I in From .. From + Count - 1 loop
         pragma Loop_Invariant (Used >= Start and then Used - Start <= I - From);
         pragma Loop_Invariant (Kept in Start .. Used);
         Value := A (I);
         if Is_Description_Byte (Value) and then not (Leading and then Is_Trimmed (Value)) then
            Leading := False;
            Put (Strings, Used, Value);
            if not Is_Trimmed (Value) then
               Kept := Used;
            end if;
         end if;
      end loop;
      Used := Kept;
      Length := Used - Start;
   end Put_Trimmed;

   procedure Put_Description
     (A       : Bytes;
      From    : Offset;
      Count   : Offset;
      Strings : in out Bytes;
      Used    : in out Offset;
      Found   : out Boolean;
      Length  : out Offset)
   is
      Start  : constant Offset := Used;
      Finish : constant Offset := From + Count;
      Runs   : Offset := 0;
      I      : Offset := From;
      Size   : Offset;
   begin
      if Count /= 0
        and then Count_Description (A, From, Count) * Printable_Share_Denominator >= Count * Printable_Share_Numerator
      then
         Put_Trimmed (A, From, Count, Strings, Used, Length);
         Found := True;
         return;
      end if;
      while I < Finish loop
         pragma Loop_Invariant (I >= From);
         pragma Loop_Invariant (Used >= Start and then Used - Start <= I - From);
         pragma Loop_Invariant (Runs <= I - From);
         pragma Loop_Invariant (if Runs = 0 then Used = Start);
         pragma Loop_Variant (Increases => I);
         Size := Offset (A (I));
         if Size >= Description_Run_Min
           and then Size <= Finish - I - 1
           and then All_Description (A, I + 1, Size)
         then
            if Runs /= 0 then
               Put (Strings, Used, Line_Feed);
            end if;
            Put_Run (A, I + 1, Size, Strings, Used);
            Runs := Runs + 1;
            I := I + 1 + Size;
         else
            I := I + 1;
         end if;
      end loop;
      Found := Runs /= 0;
      Length := Used - Start;
   end Put_Description;

   procedure Put_Path
     (A       : Bytes;
      From    : Offset;
      Count   : Offset;
      Strings : in out Bytes;
      Used    : in out Offset;
      Found   : out Boolean;
      Length  : out Offset)
   is
      Start      : constant Offset := Used;
      Finish     : constant Offset := From + Count;
      Components : Offset;
      Parts      : Offset := 0;
      I          : Offset;
      Size       : Offset;
   begin
      Found := False;
      Length := 0;
      if Count < Path_Components_At or else (for some J in Path_Magic'Range => A (From + J) /= Path_Magic (J)) then
         return;
      end if;
      Components := Offset (Be16 (A, From + Path_Count_At));
      I := From + Path_Components_At;
      for Component in 1 .. Components loop
         pragma Loop_Invariant (I >= From + Path_Components_At and then I <= Finish);
         pragma Loop_Invariant (Used >= Start and then Used - Start <= I - From - Path_Components_At);
         pragma Loop_Invariant (Parts <= I - From - Path_Components_At);
         pragma Loop_Invariant (if Parts = 0 then Used = Start);
         exit when I >= Finish;
         Size := Offset (A (I));
         exit when Size > Finish - I - 1;
         exit when not All_Printable (A, I + 1, Size);
         if Parts /= 0 then
            Put (Strings, Used, Path_Separator);
         end if;
         Put_Run (A, I + 1, Size, Strings, Used);
         Parts := Parts + 1;
         I := I + 1 + Size;
      end loop;
      Found := Parts /= 0;
      Length := Used - Start;
   end Put_Path;

   function Is_Letter (Value : U8) return Boolean is
     (Value in Character'Pos ('a') .. Character'Pos ('z') | Character'Pos ('A') .. Character'Pos ('Z'));

   function Has_Integer_Format (A : Bytes; From : Offset; Count : Offset) return Boolean is
      Finish : constant Offset := From + Count;
      Marker : Offset := Finish;
   begin
      for I in From .. Finish - 1 loop
         if A (I) = Format_Marker then
            Marker := I;
            exit;
         end if;
      end loop;
      for I in Marker + 1 .. Finish - 1 loop
         if Is_Letter (A (I)) then
            return
              A (I)
              in Character'Pos ('b')
               | Character'Pos ('d')
               | Character'Pos ('o')
               | Character'Pos ('x')
               | Character'Pos ('X');
         end if;
      end loop;
      return False;
   end Has_Integer_Format;

end Lw.Texts;
