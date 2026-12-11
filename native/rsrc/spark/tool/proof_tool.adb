with Ada.Command_Line;        use Ada.Command_Line;
with Ada.Containers.Vectors;
with Ada.Containers.Indefinite_Vectors;
with Ada.Containers.Indefinite_Ordered_Maps;
with Ada.Containers.Indefinite_Ordered_Sets;
with Ada.Directories;         use Ada.Directories;
with Ada.Characters.Handling; use Ada.Characters.Handling;
with Ada.Streams.Stream_IO;
with Ada.Strings.Fixed;       use Ada.Strings.Fixed;
with Ada.Strings.Maps;
with Ada.Strings.Unbounded;   use Ada.Strings.Unbounded;
with Ada.Text_IO;
with Ada.Text_IO.Text_Streams;
with Ada.Unchecked_Conversion;
with Interfaces;              use Interfaces;

procedure Proof_Tool is

   Failed      : exception;
   Exit_Failed : constant := 1;
   Exit_Usage  : constant := 2;
   First_Pass  : constant := 1;
   Percent     : constant := 100;
   Per_Mille   : constant := 1000;
   Nine_Nine_Nine  : constant := 999;
   Ninety_Nine     : constant := 99;
   Tenths_Per_Unit : constant := 10;
   Share_Width     : constant := 5;
   Steps_Width     : constant := 7;
   Prover_Width    : constant := 8;
   Where_Width     : constant := 44;
   Fixed_Low       : constant := -5;
   Fixed_High      : constant := 16;
   Exponent_Digits : constant := 2;
   Hex_Digits      : constant := 4;
   Fraction_Bits   : constant := 52;
   Exponent_Bias   : constant := 1023;
   Exponent_Mask   : constant := 16#7FF#;
   Word_Bits       : constant := 64;
   Surrogate_Base  : constant := 16#10000#;
   High_Surrogate  : constant := 16#D800#;
   Low_Surrogate   : constant := 16#DC00#;
   Surrogate_Bits  : constant := 10;
   Byte_Base       : constant := 16#80#;
   Spark_Suffix  : constant String := ".spark";
   Spec_Suffix   : constant String := ".ads";
   Sources       : constant String := "src/";
   Proved        : constant String := "Valid";
   Informational : constant String := "info";
   LF            : constant Character := Character'Val (10);

   type Bounded_Result is (Valid, Invalid, Unknown, Step_Limit, Out_Of_Memory);

   function Image (R : Bounded_Result) return String is
     (case R is
        when Valid         => "Valid",
        when Invalid       => "Invalid",
        when Unknown       => "Unknown",
        when Step_Limit    => "Step limit" & LF & "exceeded",
        when Out_Of_Memory => "Out of" & LF & "memory");

   type Kind is (Null_Value, Bool_Value, Number_Value, String_Value, Array_Value, Object_Value);

   type Value;
   type Value_Access is access Value;

   package Value_Vectors is new Ada.Containers.Vectors (Positive, Value_Access);
   package Text_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, String);
   package Text_Sets is new Ada.Containers.Indefinite_Ordered_Sets (String);
   package Count_Maps is new Ada.Containers.Indefinite_Ordered_Maps (String, Natural);
   package Check_Maps is new
     Ada.Containers.Indefinite_Ordered_Maps (String, Value_Vectors.Vector, "<", Value_Vectors."=");
   package Where_Maps is new Ada.Containers.Indefinite_Ordered_Maps (String, Text_Sets.Set, "<", Text_Sets."=");
   package Limit_Maps is new Ada.Containers.Indefinite_Ordered_Maps (String, Long_Long_Integer);

   type Value is record
      K     : Kind := Null_Value;
      Text  : Unbounded_String;
      Items : Value_Vectors.Vector;
      Keys  : Text_Vectors.Vector;
   end record;

   Out_Text : Unbounded_String;

   procedure Put (S : String) is
   begin
      Append (Out_Text, S);
   end Put;

   procedure Flush is
   begin
      String'Write (Ada.Text_IO.Text_Streams.Stream (Ada.Text_IO.Standard_Output), To_String (Out_Text));
      Ada.Text_IO.Flush;
      Out_Text := Null_Unbounded_String;
   end Flush;

   function Read_File (Path : String) return String is
      use Ada.Streams.Stream_IO;
      F : File_Type;
   begin
      Open (F, In_File, Path);
      declare
         S : String (1 .. Natural (Size (F)));
      begin
         String'Read (Stream (F), S);
         Close (F);
         return S;
      end;
   end Read_File;

   procedure Write_File (Path : String; Data : String) is
      use Ada.Streams.Stream_IO;
      F : File_Type;
   begin
      Create (F, Out_File, Path);
      String'Write (Stream (F), Data);
      Close (F);
   end Write_File;

   function Join (A, B : String) return String is (A & "/" & B);

   Blank : constant Ada.Strings.Maps.Character_Set := Ada.Strings.Maps.To_Set (" " & LF & ASCII.CR & ASCII.HT);

   function Trim (S : String) return String is (Ada.Strings.Fixed.Trim (S, Blank, Blank));

   function Decimal (N : Long_Long_Integer) return String is (Trim (N'Image));

   function Decimal (N : Natural) return String is (Trim (N'Image));

   function Parse (Data : String) return Value_Access is
      At_Char : Positive := Data'First;

      function Peek return Character is (if At_Char <= Data'Last then Data (At_Char) else Character'Val (0));

      procedure Skip is
      begin
         while At_Char <= Data'Last and then Data (At_Char) in ' ' | LF | ASCII.CR | ASCII.HT loop
            At_Char := At_Char + 1;
         end loop;
      end Skip;

      procedure Expect (C : Character) is
      begin
         Skip;
         if Peek /= C then
            raise Failed with "bad JSON";
         end if;
         At_Char := At_Char + 1;
      end Expect;

      function Hex return Natural is
         V : constant Natural := Natural'Value ("16#" & Data (At_Char .. At_Char + Hex_Digits - 1) & "#");
      begin
         At_Char := At_Char + Hex_Digits;
         return V;
      end Hex;

      procedure Put_Code (S : in out Unbounded_String; C : Natural) is
      begin
         if C < Byte_Base then
            Append (S, Character'Val (C));
         elsif C < 16#800# then
            Append (S, Character'Val (16#C0# + C / 2 ** 6));
            Append (S, Character'Val (Byte_Base + C mod 2 ** 6));
         elsif C < Surrogate_Base then
            Append (S, Character'Val (16#E0# + C / 2 ** 12));
            Append (S, Character'Val (Byte_Base + C / 2 ** 6 mod 2 ** 6));
            Append (S, Character'Val (Byte_Base + C mod 2 ** 6));
         else
            Append (S, Character'Val (16#F0# + C / 2 ** 18));
            Append (S, Character'Val (Byte_Base + C / 2 ** 12 mod 2 ** 6));
            Append (S, Character'Val (Byte_Base + C / 2 ** 6 mod 2 ** 6));
            Append (S, Character'Val (Byte_Base + C mod 2 ** 6));
         end if;
      end Put_Code;

      function Text_Of return Unbounded_String is
         S : Unbounded_String;
         C : Natural;
      begin
         Expect ('"');
         while Peek /= '"' loop
            if Peek = '\' then
               At_Char := At_Char + 1;
               case Peek is
                  when 'n' => Append (S, LF);
                  when 'r' => Append (S, ASCII.CR);
                  when 't' => Append (S, ASCII.HT);
                  when 'b' => Append (S, ASCII.BS);
                  when 'f' => Append (S, ASCII.FF);
                  when 'u' =>
                     At_Char := At_Char + 1;
                     C := Hex;
                     if C in High_Surrogate .. Low_Surrogate - 1 and then Peek = '\' then
                        At_Char := At_Char + 2;
                        C := Surrogate_Base + (C - High_Surrogate) * 2 ** Surrogate_Bits + (Hex - Low_Surrogate);
                     end if;
                     Put_Code (S, C);
                     At_Char := At_Char - 1;
                  when others => Append (S, Peek);
               end case;
            else
               Append (S, Peek);
            end if;
            At_Char := At_Char + 1;
         end loop;
         At_Char := At_Char + 1;
         return S;
      end Text_Of;

      function Element return Value_Access is
         V : constant Value_Access := new Value;
      begin
         Skip;
         case Peek is
            when '{' =>
               V.K := Object_Value;
               At_Char := At_Char + 1;
               Skip;
               if Peek = '}' then
                  At_Char := At_Char + 1;
                  return V;
               end if;
               loop
                  declare
                     Name : constant String := To_String (Text_Of);
                     Item : Value_Access;
                     Seen : Natural := 0;
                  begin
                     Expect (':');
                     Item := Element;
                     for I in 1 .. Natural (V.Keys.Length) loop
                        if V.Keys (I) = Name then
                           Seen := I;
                        end if;
                     end loop;
                     if Seen = 0 then
                        V.Keys.Append (Name);
                        V.Items.Append (Item);
                     else
                        V.Items.Replace_Element (Seen, Item);
                     end if;
                  end;
                  Skip;
                  exit when Peek /= ',';
                  At_Char := At_Char + 1;
               end loop;
               Expect ('}');
            when '[' =>
               V.K := Array_Value;
               At_Char := At_Char + 1;
               Skip;
               if Peek = ']' then
                  At_Char := At_Char + 1;
                  return V;
               end if;
               loop
                  V.Items.Append (Element);
                  Skip;
                  exit when Peek /= ',';
                  At_Char := At_Char + 1;
               end loop;
               Expect (']');
            when '"' =>
               V.K := String_Value;
               V.Text := Text_Of;
            when 't' | 'f' =>
               V.K := Bool_Value;
               V.Text := To_Unbounded_String (if Peek = 't' then "true" else "false");
               At_Char := At_Char + Length (V.Text);
            when 'n' =>
               At_Char := At_Char + 4;
            when others =>
               V.K := Number_Value;
               while Peek in '0' .. '9' | '-' | '+' | '.' | 'e' | 'E' loop
                  Append (V.Text, Peek);
                  At_Char := At_Char + 1;
               end loop;
         end case;
         return V;
      end Element;
   begin
      return Element;
   end Parse;

   function Load (Path : String) return Value_Access is (Parse (Read_File (Path)));

   No_Value : constant Value_Access := new Value;

   function Field (V : Value_Access; Name : String) return Value_Access is
   begin
      if V.K = Object_Value then
         for I in 1 .. Natural (V.Keys.Length) loop
            if V.Keys (I) = Name then
               return V.Items (I);
            end if;
         end loop;
      end if;
      return No_Value;
   end Field;

   function Items (V : Value_Access) return Value_Vectors.Vector is
     (if V.K = Array_Value then V.Items else Value_Vectors.Empty_Vector);

   function Text (V : Value_Access) return String is
     (if V.K in String_Value | Number_Value then To_String (V.Text) else "");

   function Whole_Number (V : Value_Access) return Long_Long_Integer is
   begin
      return Long_Long_Integer'Value (Text (V));
   exception
      when Constraint_Error =>
         return 0;
   end Whole_Number;

   function Key (Check : Value_Access) return String is
     (Text (Field (Check, "check_file")) & ":" & Text (Field (Check, "check_line")) & ":"
      & Text (Field (Check, "check_col")) & ":" & Text (Field (Check, "rule")));

   function Hex4 (N : Natural) return String is
      Digits_Of : constant String := "0123456789abcdef";
      S         : String (1 .. Hex_Digits);
      R         : Natural := N;
   begin
      for I in reverse S'Range loop
         S (I) := Digits_Of (R mod 16 + 1);
         R := R / 16;
      end loop;
      return S;
   end Hex4;

   procedure Dump_String (Into : in out Unbounded_String; S : String) is
      I : Positive := S'First;
      C : Natural;
      N : Natural;
      U : Natural;
   begin
      Append (Into, '"');
      while I <= S'Last loop
         C := Character'Pos (S (I));
         N := (if C < Byte_Base then 1 elsif C < 16#E0# then 2 elsif C < 16#F0# then 3 else 4);
         if N > 1 then
            C := C mod (2 ** (7 - N));
            for J in 1 .. N - 1 loop
               C := C * 2 ** 6 + Character'Pos (S (I + J)) mod 2 ** 6;
            end loop;
         end if;
         I := I + N;
         case C is
            when Character'Pos ('"') => Append (Into, "\""");
            when Character'Pos ('\') => Append (Into, "\\");
            when 10 => Append (Into, "\n");
            when 13 => Append (Into, "\r");
            when 9 => Append (Into, "\t");
            when 8 => Append (Into, "\b");
            when 12 => Append (Into, "\f");
            when Character'Pos (' ') .. Character'Pos ('!') | Character'Pos ('#') .. Character'Pos ('[')
               | Character'Pos (']') .. Character'Pos ('~') =>
               Append (Into, Character'Val (C));
            when others =>
               if C >= Surrogate_Base then
                  U := C - Surrogate_Base;
                  Append (Into, "\u" & Hex4 (High_Surrogate + U / 2 ** Surrogate_Bits) & "\u"
                          & Hex4 (Low_Surrogate + U mod 2 ** Surrogate_Bits));
               else
                  Append (Into, "\u" & Hex4 (C));
               end if;
         end case;
      end loop;
      Append (Into, '"');
   end Dump_String;

   function Repr (Number : String) return String is
      Digits_Of : Unbounded_String;
      Exponent  : Integer := 0;
      Point     : Integer := 0;
      Seen      : Boolean := False;
      E_At      : constant Natural := Index (Number, "e") + Index (Number, "E");
      Mantissa  : constant String := (if E_At = 0 then Number else Number (Number'First .. E_At - 1));
      Negative  : constant Boolean := Mantissa'Length > 0 and then Mantissa (Mantissa'First) = '-';
      Lead      : Natural;
      D         : Natural;
   begin
      for C of Mantissa loop
         if C = '.' then
            Seen := True;
         elsif C in '0' .. '9' then
            if Length (Digits_Of) > 0 or else C /= '0' then
               Append (Digits_Of, C);
               if not Seen then
                  Point := Point + 1;
               end if;
            elsif Seen then
               Point := Point - 1;
            end if;
         end if;
      end loop;
      if E_At /= 0 then
         Exponent := Integer'Value (Number (E_At + 1 .. Number'Last));
      end if;
      while Length (Digits_Of) > 1 and then Element (Digits_Of, Length (Digits_Of)) = '0' loop
         Delete (Digits_Of, Length (Digits_Of), Length (Digits_Of));
      end loop;
      if Length (Digits_Of) = 0 then
         return (if Negative then "-0.0" else "0.0");
      end if;
      Exponent := Exponent + Point - 1;
      D := Length (Digits_Of);
      declare
         Ds   : constant String := To_String (Digits_Of);
         Sign : constant String := (if Negative then "-" else "");
         Mag  : constant String := Trim (Natural'Image (abs Exponent));
      begin
         if Exponent <= Fixed_Low or else Exponent >= Fixed_High then
            return Sign & Ds (1) & (if D > 1 then "." & Ds (2 .. D) else "") & "e" & (if Exponent < 0 then "-" else "+")
              & (Exponent_Digits - Mag'Length) * '0' & Mag;
         elsif Exponent < 0 then
            return Sign & "0." & (-Exponent - 1) * '0' & Ds;
         end if;
         Lead := Exponent + 1;
         if D <= Lead then
            return Sign & Ds & (Lead - D) * '0' & ".0";
         end if;
         return Sign & Ds (1 .. Lead) & "." & Ds (Lead + 1 .. D);
      end;
   end Repr;

   procedure Dump (Into : in out Unbounded_String; V : Value_Access) is
   begin
      case V.K is
         when Null_Value => Append (Into, "null");
         when Bool_Value => Append (Into, V.Text);
         when Number_Value =>
            if Index (V.Text, ".") = 0 and then Index (V.Text, "e") = 0 and then Index (V.Text, "E") = 0 then
               Append (Into, V.Text);
            else
               Append (Into, Repr (To_String (V.Text)));
            end if;
         when String_Value => Dump_String (Into, To_String (V.Text));
         when Array_Value =>
            Append (Into, '[');
            for I in 1 .. Natural (V.Items.Length) loop
               if I > 1 then
                  Append (Into, ", ");
               end if;
               Dump (Into, V.Items (I));
            end loop;
            Append (Into, ']');
         when Object_Value =>
            Append (Into, '{');
            for I in 1 .. Natural (V.Items.Length) loop
               if I > 1 then
                  Append (Into, ", ");
               end if;
               Dump_String (Into, V.Keys (I));
               Append (Into, ": ");
               Dump (Into, V.Items (I));
            end loop;
            Append (Into, '}');
      end case;
   end Dump;

   procedure Save (Path : String; V : Value_Access) is
      Data : Unbounded_String;
   begin
      Dump (Data, V);
      Write_File (Path, To_String (Data));
   end Save;

   function Spark_Files (Dir : String) return Text_Sets.Set is
      Names  : Text_Sets.Set;
      Search : Search_Type;
      Item   : Directory_Entry_Type;
   begin
      if not Exists (Dir) then
         return Names;
      end if;
      Start_Search (Search, Dir, "*" & Spark_Suffix, [Ordinary_File | Special_File => True, Directory => False]);
      while More_Entries (Search) loop
         Get_Next_Entry (Search, Item);
         Names.Include (Simple_Name (Item));
      end loop;
      End_Search (Search);
      return Names;
   end Spark_Files;

   procedure Attempts (Goal : Value_Access; Into : in out Value_Vectors.Vector; Names : in out Text_Vectors.Vector) is
      P : constant Value_Access := Field (Goal, "proof_attempts");
      T : constant Value_Access := Field (Goal, "transformations");
   begin
      if P.K = Object_Value then
         for I in 1 .. Natural (P.Items.Length) loop
            Names.Append (P.Keys (I));
            Into.Append (P.Items (I));
         end loop;
      end if;
      if T.K = Object_Value then
         for C of T.Items loop
            if C.K = Array_Value then
               for G of C.Items loop
                  Attempts (G, Into, Names);
               end loop;
            else
               Attempts (C, Into, Names);
            end if;
         end loop;
      end if;
   end Attempts;

   Pass : Integer := 0;

   procedure Fail (Message : String) is
   begin
      Put ("prove.sh: pass" & Pass'Image & ": " & Message & LF);
      Flush;
      Set_Exit_Status (Exit_Failed);
      raise Failed;
   end Fail;

   procedure Guard (Unit : Value_Access) is
   begin
      for Check of Items (Field (Unit, "proof")) loop
         for Goal of Items (Field (Check, "check_tree")) loop
            declare
               Found : Value_Vectors.Vector;
               Names : Text_Vectors.Vector;
            begin
               Attempts (Goal, Found, Names);
               for I in 1 .. Natural (Found.Length) loop
                  declare
                     Result : constant String := Text (Field (Found (I), "result"));
                     Ok     : Boolean := False;
                     Shown  : String := Result;
                  begin
                     for B in Bounded_Result loop
                        Ok := Ok or else Index (Result, Image (B)) = Result'First;
                     end loop;
                     if not Ok then
                        for C of Shown loop
                           if C = LF then
                              C := ' ';
                           end if;
                        end loop;
                        Fail (Names (I) & " ended with """ & Shown & """ on " & Key (Check));
                     end if;
                  end;
               end loop;
            end;
         end loop;
      end loop;
   end Guard;

   procedure Tally (Results, Record_Dir : String) is
      Total      : Natural := 0;
      Left       : Text_Sets.Set;
      Wheres     : Text_Sets.Set;
      Total_Path : constant String := Join (Record_Dir, "total");
      Left_Text  : Unbounded_String;
      Line_Text  : Unbounded_String;
   begin
      if Pass = First_Pass then
         Create_Path (Record_Dir);
         declare
            Search : Search_Type;
            Item   : Directory_Entry_Type;
         begin
            Start_Search (Search, Record_Dir, "", [Ordinary_File | Special_File => True, Directory => False]);
            while More_Entries (Search) loop
               Get_Next_Entry (Search, Item);
               Delete_File (Full_Name (Item));
            end loop;
            End_Search (Search);
         end;
         for Name of Spark_Files (Results) loop
            if Exists (Sources & Name (Name'First .. Name'Last - Spark_Suffix'Length) & Spec_Suffix) then
               declare
                  Unit : constant Value_Access := Load (Join (Results, Name));
               begin
                  Guard (Unit);
                  Save (Join (Record_Dir, Name), Unit);
               end;
            end if;
         end loop;
      else
         declare
            Listed : Where_Maps.Map;
            Data   : constant String := Read_File (Join (Record_Dir, "left"));
            From   : Positive := Data'First;
            Stop   : Natural;
         begin
            while From <= Data'Last loop
               Stop := Index (Data (From .. Data'Last), [LF]);
               if Stop = 0 then
                  Stop := Data'Last + 1;
               end if;
               declare
                  Line  : constant String := Trim (Data (From .. Stop - 1));
                  Space : constant Natural := Index (Line, " ");
               begin
                  if Space > 0 then
                     declare
                        Name  : constant String := Line (Line'First .. Space - 1);
                        Where : constant String := Trim (Line (Space + 1 .. Line'Last));
                     begin
                        if not Listed.Contains (Name) then
                           Listed.Insert (Name, Text_Sets.Empty_Set);
                        end if;
                        Listed (Name).Include (Where);
                     end;
                  end if;
               end;
               From := Stop + 1;
            end loop;
            for C in Listed.Iterate loop
               declare
                  Name        : constant String := Where_Maps.Key (C);
                  Chosen      : constant Text_Sets.Set := Where_Maps.Element (C);
                  Path        : constant String := Join (Results, Name);
                  Record_Path : constant String := Join (Record_Dir, Name);
                  Fresh_Unit  : Value_Access;
                  Unit        : Value_Access;
                  Fresh       : Check_Maps.Map;
                  Old         : Count_Maps.Map;
                  Proof       : constant Value_Access := new Value'(K => Array_Value, others => <>);
               begin
                  if not Exists (Path) then
                     Fail ("no results for " & Name);
                  end if;
                  Fresh_Unit := Load (Path);
                  Guard (Fresh_Unit);
                  for Check of Items (Field (Fresh_Unit, "proof")) loop
                     if not Fresh.Contains (Key (Check)) then
                        Fresh.Insert (Key (Check), Value_Vectors.Empty_Vector);
                     end if;
                     Fresh (Key (Check)).Append (Check);
                  end loop;
                  Unit := Load (Record_Path);
                  for Check of Items (Field (Unit, "proof")) loop
                     if Old.Contains (Key (Check)) then
                        Old (Key (Check)) := Old (Key (Check)) + 1;
                     else
                        Old.Insert (Key (Check), 1);
                     end if;
                  end loop;
                  for Where of Chosen loop
                     declare
                        Now    : constant Natural :=
                          (if Fresh.Contains (Where) then Natural (Fresh (Where).Length) else 0);
                        Before : constant Natural := (if Old.Contains (Where) then Old (Where) else 0);
                     begin
                        if Now /= Before then
                           Fail (Where & " is reported" & Now'Image & " times, not" & Before'Image);
                        end if;
                     end;
                  end loop;
                  for Check of Items (Field (Unit, "proof")) loop
                     if not Chosen.Contains (Key (Check)) then
                        Proof.Items.Append (Check);
                     elsif Fresh.Contains (Key (Check)) then
                        Proof.Items.Append (Fresh (Key (Check)));
                        Fresh.Delete (Key (Check));
                     end if;
                  end loop;
                  for I in 1 .. Natural (Unit.Keys.Length) loop
                     if Unit.Keys (I) = "proof" then
                        Unit.Items.Replace_Element (I, Proof);
                     end if;
                  end loop;
                  Save (Record_Path, Unit);
               end;
            end loop;
         end;
      end if;
      for Name of Spark_Files (Record_Dir) loop
         declare
            Unit : constant Value_Access := Load (Join (Record_Dir, Name));
         begin
            for Check of Items (Field (Unit, "flow")) loop
               if Text (Field (Check, "severity")) /= Informational then
                  Fail ("flow analysis leaves " & Key (Check));
               end if;
            end loop;
            for Check of Items (Field (Unit, "proof")) loop
               if Text (Field (Check, "severity")) /= Informational then
                  Left.Include (Name & " " & Key (Check) & LF);
               end if;
            end loop;
            Total := Total + Natural (Items (Field (Unit, "flow")).Length)
              + Natural (Items (Field (Unit, "proof")).Length);
         end;
      end loop;
      if Pass = First_Pass then
         Write_File (Total_Path, Decimal (Total) & LF);
      end if;
      declare
         First : constant Natural := Natural'Value (Trim (Read_File (Total_Path)));
      begin
         if Total /= First then
            Fail ("the record holds" & Total'Image & " checks, not the" & First'Image & " of the first pass");
         end if;
      end;
      for Line of Left loop
         Append (Left_Text, Line);
         declare
            Space : constant Natural := Index (Line, " ");
         begin
            Wheres.Include (Line (Space + 1 .. Line'Last));
         end;
      end loop;
      Write_File (Join (Record_Dir, "left"), To_String (Left_Text));
      for Where of Wheres loop
         Append (Line_Text, Where);
      end loop;
      Write_File (Join (Record_Dir, "lines"), To_String (Line_Text));
      if Natural (Left.Length) > 0 then
         Put ("prove.sh: pass" & Pass'Image & " leaves" & Left.Length'Image & " of" & Total'Image & " checks" & LF);
      else
         Put ("prove.sh: every check is proved (" & Decimal (Total) & " checks)" & LF);
      end if;
   end Tally;

   type Use_Of is record
      Share  : Long_Float := 0.0;
      Steps  : Long_Long_Integer := 0;
      Prover : Unbounded_String;
      Known  : Boolean := False;
   end record;

   function Less (A, B : Use_Of) return Boolean is
     (if A.Share /= B.Share then A.Share < B.Share
      elsif A.Steps /= B.Steps then A.Steps < B.Steps
      else A.Prover < B.Prover);

   Limits : Limit_Maps.Map;

   function Cheapest (Goal : Value_Access) return Use_Of is
      Best : Use_Of;
      P    : constant Value_Access := Field (Goal, "proof_attempts");
      T    : constant Value_Access := Field (Goal, "transformations");
   begin
      if P.K = Object_Value then
         for I in 1 .. Natural (P.Items.Length) loop
            if Text (Field (P.Items (I), "result")) = Proved then
               declare
                  Steps : constant Long_Long_Integer := Whole_Number (Field (P.Items (I), "steps"));
                  Lower : constant String := To_Lower (P.Keys (I));
                  Use_It : Use_Of :=
                    (Share => 0.0, Steps => Steps, Prover => To_Unbounded_String (P.Keys (I)), Known => True);
               begin
                  if Limits.Contains (Lower) then
                     Use_It.Share := Long_Float (Steps * Percent) / Long_Float (Limits (Lower));
                  end if;
                  if not Best.Known or else Less (Use_It, Best) then
                     Best := Use_It;
                  end if;
               end;
            end if;
         end loop;
      end if;
      if T.K = Object_Value then
         for C of T.Items loop
            declare
               Children : Value_Vectors.Vector;
               Split    : Use_Of;
               Whole    : Boolean := True;
               Part     : Use_Of;
            begin
               if C.K = Array_Value then
                  Children := C.Items;
               else
                  Children.Append (C);
               end if;
               if not Children.Is_Empty then
                  for G of Children loop
                     Part := Cheapest (G);
                     if not Part.Known then
                        Whole := False;
                        exit;
                     end if;
                     if not Split.Known or else Less (Split, Part) then
                        Split := Part;
                     end if;
                  end loop;
                  if Whole and then (not Best.Known or else Less (Split, Best)) then
                     Best := Split;
                  end if;
               end if;
            end;
         end loop;
      end if;
      return Best;
   end Cheapest;

   function Tenths (X : Long_Float) return Unsigned_64 is
      function Bits_Of is new Ada.Unchecked_Conversion (Long_Float, Unsigned_64);
      Bits     : constant Unsigned_64 := Bits_Of (X);
      Raw_Exp  : constant Integer := Integer (Shift_Right (Bits, Fraction_Bits) and Exponent_Mask);
      Fraction : constant Unsigned_64 := Bits and (Shift_Left (1, Fraction_Bits) - 1);
      Mantissa : Unsigned_64;
      Shift    : Integer;
      Scaled   : Unsigned_64;
      Q, R, Half : Unsigned_64;
   begin
      if Raw_Exp = 0 and then Fraction = 0 then
         return 0;
      end if;
      Mantissa := (if Raw_Exp = 0 then Fraction else Fraction or Shift_Left (1, Fraction_Bits));
      Shift := (if Raw_Exp = 0 then 1 else Raw_Exp) - Exponent_Bias - Fraction_Bits;
      Scaled := Mantissa * Tenths_Per_Unit;
      if Shift >= 0 then
         return Shift_Left (Scaled, Shift);
      elsif -Shift >= Word_Bits then
         return 0;
      end if;
      Q := Shift_Right (Scaled, -Shift);
      R := Scaled - Shift_Left (Q, -Shift);
      Half := Shift_Left (1, -Shift - 1);
      return Q + (if R > Half or else (R = Half and then Q mod 2 = 1) then 1 else 0);
   end Tenths;

   function Fixed1 (X : Long_Float) return String is
      T : constant Unsigned_64 := Tenths (X);
   begin
      return Trim (Unsigned_64'Image (T / Tenths_Per_Unit)) & "." & Trim (Unsigned_64'Image (T mod Tenths_Per_Unit));
   end Fixed1;

   function Right (S : String; Width : Natural) return String is
     ((if S'Length < Width then (Width - S'Length) * ' ' else "") & S);

   function Left_Of (S : String; Width : Natural) return String is
     (S & (if S'Length < Width then (Width - S'Length) * ' ' else ""));

   function Value_After (Line, Prefix : String; Digits_Only : Boolean) return String is
      From : Positive := Line'First;
      At_P : Natural;
      Stop : Natural;
   begin
      loop
         At_P := Index (Line (From .. Line'Last), Prefix);
         exit when At_P = 0;
         Stop := At_P + Prefix'Length;
         while Stop <= Line'Last
           and then (if Digits_Only then Line (Stop) in '0' .. '9'
                     else Line (Stop) not in ' ' | ASCII.HT | LF | ASCII.CR | ASCII.VT | ASCII.FF)
         loop
            Stop := Stop + 1;
         end loop;
         if Stop > At_P + Prefix'Length then
            return Line (At_P + Prefix'Length .. Stop - 1);
         end if;
         From := At_P + Prefix'Length;
         exit when From > Line'Last;
      end loop;
      return "";
   end Value_After;

   type Measured is record
      Use_It : Use_Of;
      Where  : Unbounded_String;
      Rule   : Unbounded_String;
   end record;

   function More (A, B : Measured) return Boolean is
     (if Less (A.Use_It, B.Use_It) then False
      elsif Less (B.Use_It, A.Use_It) then True
      elsif A.Where /= B.Where then A.Where > B.Where
      else A.Rule > B.Rule);

   package Measured_Vectors is new Ada.Containers.Vectors (Positive, Measured);
   package Measured_Sorting is new Measured_Vectors.Generic_Sorting (More);
   package Share_Vectors is new Ada.Containers.Vectors (Positive, Long_Float);
   package Share_Sorting is new Share_Vectors.Generic_Sorting;

   function Margin (Results, Prove : String; Share_Percent : Long_Long_Integer; Listed : Natural) return Integer is
      Script    : constant String := Read_File (Prove);
      From      : Positive := Script'First;
      Stop      : Natural;
      Checks    : Measured_Vectors.Vector;
      Unproved  : Text_Vectors.Vector;
      Shares    : Share_Vectors.Vector;
      Over      : Boolean := False;
      First     : Boolean := True;
   begin
      while From <= Script'Last loop
         Stop := Index (Script (From .. Script'Last), [LF]);
         if Stop = 0 then
            Stop := Script'Last + 1;
         end if;
         declare
            Line    : constant String := Script (From .. Stop - 1);
            Provers : constant String := Value_After (Line, "--prover=", False);
            Steps   : constant String := Value_After (Line, "--steps=", True);
            Start   : Positive := Provers'First;
            Comma   : Natural;
         begin
            if Provers /= "" and then Steps /= "" then
               loop
                  Comma := Index (Provers (Start .. Provers'Last), ",");
                  declare
                     Name : constant String :=
                       To_Lower (Provers (Start .. (if Comma = 0 then Provers'Last else Comma - 1)));
                  begin
                     if not Limits.Contains (Name) then
                        Limits.Insert (Name, Long_Long_Integer'Value (Steps));
                     elsif Limits (Name) < Long_Long_Integer'Value (Steps) then
                        Limits (Name) := Long_Long_Integer'Value (Steps);
                     end if;
                  end;
                  exit when Comma = 0;
                  Start := Comma + 1;
               end loop;
            end if;
         end;
         From := Stop + 1;
      end loop;
      if Limits.Is_Empty then
         Put ("proof_margin: prove.sh names no prover with a step limit" & LF);
         return Exit_Failed;
      end if;
      for Name of Spark_Files (Results) loop
         for Check of Items (Field (Load (Join (Results, Name)), "proof")) loop
            declare
               Where : constant String :=
                 Text (Field (Check, "file")) & ":" & Text (Field (Check, "line")) & ":" & Text (Field (Check, "col"));
               Worst : Use_Of;
               Whole : Boolean := True;
               Part  : Use_Of;
            begin
               for G of Items (Field (Check, "check_tree")) loop
                  Part := Cheapest (G);
                  if not Part.Known then
                     Whole := False;
                  elsif not Worst.Known or else Less (Worst, Part) then
                     Worst := Part;
                  end if;
               end loop;
               if Text (Field (Check, "severity")) /= Informational or else not Whole then
                  Unproved.Append (Where);
               else
                  if not Worst.Known then
                     Worst := (Share => 0.0, Steps => 0, Prover => To_Unbounded_String ("none"), Known => True);
                  end if;
                  Checks.Append
                    (Measured'(Use_It => Worst, Where => To_Unbounded_String (Where),
                               Rule   => To_Unbounded_String (Text (Field (Check, "rule")))));
               end if;
            end;
         end loop;
      end loop;
      Measured_Sorting.Sort (Checks);
      Put ("proof_margin:" & Checks.Length'Image & " checks proved by a prover; step limits ");
      for C in Limits.Iterate loop
         if not First then
            Put (", ");
         end if;
         First := False;
         Put (Limit_Maps.Key (C) & " " & Decimal (Limit_Maps.Element (C)));
      end loop;
      Put ("; allowed " & Decimal (Share_Percent) & "% of a limit" & LF);
      if not Checks.Is_Empty then
         for C of Checks loop
            Shares.Append (C.Use_It.Share);
         end loop;
         Share_Sorting.Sort (Shares);
         declare
            Count : constant Natural := Natural (Shares.Length);
         begin
            Put ("proof_margin: largest share " & Fixed1 (Shares (Count)) & "%, 99.9th percentile "
                 & Fixed1 (Shares (Count * Nine_Nine_Nine / Per_Mille + 1)) & "%, 99th percentile "
                 & Fixed1 (Shares (Count * Ninety_Nine / Percent + 1)) & "%" & LF);
         end;
      end if;
      for I in 1 .. Natural'Min (Listed, Natural (Checks.Length)) loop
         declare
            C : constant Measured := Checks (I);
         begin
            Put ("  " & Right (Fixed1 (C.Use_It.Share), Share_Width) & "% "
                 & Right (Decimal (C.Use_It.Steps), Steps_Width)
                 & " " & Left_Of (To_String (C.Use_It.Prover), Prover_Width) & " "
                 & Left_Of (To_String (C.Where), Where_Width) & " " & To_String (C.Rule) & LF);
         end;
      end loop;
      for Where of Unproved loop
         Put ("proof_margin: unproved: " & Where & LF);
      end loop;
      for C of Checks loop
         if C.Use_It.Share > Long_Float (Share_Percent) then
            Over := True;
            Put ("proof_margin: " & To_String (C.Where) & " (" & To_String (C.Rule) & ") needs "
                 & Decimal (C.Use_It.Steps)
                 & " steps of " & To_String (C.Use_It.Prover) & ", " & Fixed1 (C.Use_It.Share) & "% of its limit" & LF);
         end if;
      end loop;
      return (if Over or else not Unproved.Is_Empty or else Checks.Is_Empty then Exit_Failed else 0);
   end Margin;

begin
   if Argument_Count = 4 and then Argument (1) = "tally" then
      Pass := Integer'Value (Argument (2));
      Tally (Argument (3), Argument (4));
      Flush;
   elsif Argument_Count = 5 and then Argument (1) = "margin" then
      declare
         Status : constant Integer :=
           Margin (Argument (2), Argument (3), Long_Long_Integer'Value (Argument (4)), Natural'Value (Argument (5)));
      begin
         Flush;
         Set_Exit_Status (Exit_Status (Status));
      end;
   else
      Ada.Text_IO.Put_Line
        (Ada.Text_IO.Standard_Error,
         "usage: proof_tool tally PASS RESULTS RECORD | proof_tool margin RESULTS PROVE_SH SHARE_PERCENT LISTED");
      Set_Exit_Status (Exit_Usage);
   end if;
exception
   when Failed =>
      null;
end Proof_Tool;
