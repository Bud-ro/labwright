with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Strings.Fixed;
with Lw;                    use Lw;
with Lw.Rows;               use Lw.Rows;
with Lw.Table_Rows;         use Lw.Table_Rows;
with Lw.Heap_Format;        use Lw.Heap_Format;
with Lw.Heap_Ids;
with Lw.Structure_Work;     use Lw.Structure_Work;
with Lw.Constant_Codes;     use Lw.Constant_Codes;
with Lw.Constant_Decode;

package body Graph_Laws is

   package Structures is new Rows_Of (Structure_Row, T_Structure);
   package Frames is new Rows_Of (Frame_Row, T_Frame);
   package Case_Ranges is new Rows_Of (Case_Range_Row, T_Case_Range);
   package Objects is new Rows_Of (Object_Row, T_Object);
   package Records is new Rows_Of (Record_Row, T_Record);
   package Attributes is new Rows_Of (Attribute_Row, T_Attribute);
   package Constants is new Rows_Of (Constant_Row, T_Constant);
   package Derived_Words is new Rows_Of (Word_Row, T_Derived_Word);
   package Type_Rows is new Rows_Of (Type_Row, T_Type);
   package Views is new Rows_Of (Type_View_Row, T_Type_View);
   package Members is new Rows_Of (Type_Member_Row, T_Type_Member);
   package Derived_Texts is new Rows_Of (Text_Row, T_Derived_Text);

   function Last (N : U32) return Row_Index'Base is (Row_Index'Base (N) - 1);

   function Tables (List : Table_List) return Table_List_Ref is (new Table_List'(List));

   function In_Run (Row, First, N : U32) return Boolean is (Row >= First and then Row - First < N);

   Ids_Attribute : constant := 0;
   Select_Count  : U32 := None;
   Named         : Boolean := False;

   procedure Name_Attributes (C : Context) is
      Na : U32;
      A  : constant Attributes.Row_Access := Attributes.Get (C, Na);
   begin
      if Named then
         return;
      end if;
      Named := True;
      for I in 0 .. Last (Na) loop
         if A (I).Space = Ids_Attribute and then Catalogue_Text (A (I).Name) = "selectNRightType" then
            Select_Count := U32 (A (I).Id);
            return;
         end if;
      end loop;
   end Name_Attributes;

   function Is_Attribute (R : Record_Row; Id : U32) return Boolean is
     (U32 (R.Id) = Id
      and then (R.Shape = Code (Lw.Heap_Format.Number)
                or else (R.Shape = Code (Counted) and then not Has (R.Form, Opcode))));

   procedure Structure_Frames_Owned (C : in out Context) is
      Ns, Nf : U32;
      S      : constant Structures.Row_Access := Structures.Get (C, Ns);
      F      : constant Frames.Row_Access := Frames.Get (C, Nf);
      Owned  : U64 := 0;
      Top    : U64 := 0;
   begin
      for I in 0 .. Last (Ns) loop
         Owned := Owned + U64 (S (I).Frames_Count);
         for J in 0 .. Last (S (I).Frames_Count) loop
            declare
               K : constant U32 := U32 (J);
               X : constant Frame_Row := F (Row_Index (S (I).Frames_First + K));
            begin
               if X.Structure /= U32 (I) or else X.Index /= K then
                  Fail (C, T_Frame, S (I).Frames_First + K, "structure" & X.Structure'Image & " index" & X.Index'Image
                        & " in the run of structure" & I'Image & " at" & K'Image);
               end if;
            end;
         end loop;
         if S (I).Shown /= None and then not In_Run (S (I).Shown, S (I).Frames_First, S (I).Frames_Count) then
            Fail (C, T_Structure, U32 (I), "shows frame" & S (I).Shown'Image & ", not one of its own");
         end if;
         if S (I).Default_Frame /= None
           and then not In_Run (S (I).Default_Frame, S (I).Frames_First, S (I).Frames_Count)
         then
            Fail (C, T_Structure, U32 (I), "defaults to frame" & S (I).Default_Frame'Image & ", not one of its own");
         end if;
      end loop;
      for I in 0 .. Last (Nf) loop
         if F (I).Structure = None then
            Top := Top + 1;
         end if;
      end loop;
      if Owned + Top /= U64 (Nf) then
         Fail (C, T_Frame, None, Nf'Image & " frames," & Owned'Image & " owned by structures and" & Top'Image
               & " top frames");
      end if;
   end Structure_Frames_Owned;

   Heap_Diagram : constant := 0;

   procedure Top_Frames_Are_Diagrams (C : in out Context) is
      Nf, No : U32;
      F      : constant Frames.Row_Access := Frames.Get (C, Nf);
      O      : constant Objects.Row_Access := Objects.Get (C, No);
      Roots  : U64 := 0;
      Tops   : U64 := 0;
   begin
      for I in 0 .. Last (No) loop
         if O (I).Parent = None and then O (I).Heap = Heap_Diagram then
            Roots := Roots + 1;
         end if;
      end loop;
      for I in 0 .. Last (Nf) loop
         if F (I).Structure = None then
            Tops := Tops + 1;
            declare
               Obj : constant Object_Row := O (Row_Index (F (I).Object));
               P   : constant U32 := Obj.Parent;
            begin
               if Obj.Role /= Lw.Heap_Ids.Code (Lw.Heap_Ids.Frame_Role) or else P = None
                 or else O (Row_Index (P)).Parent /= None or else O (Row_Index (P)).Heap /= Heap_Diagram
               then
                  Fail (C, T_Frame, U32 (I), "a top frame on object" & F (I).Object'Image
                        & ", not a frame whose parent is a diagram root");
               end if;
            end;
         end if;
      end loop;
      if Tops /= Roots then
         Fail (C, T_Frame, None, Tops'Image & " top frames for" & Roots'Image & " diagram roots");
      end if;
   end Top_Frames_Are_Diagrams;

   procedure Case_Frames_Reachable (C : in out Context) is
      Ns, Nf : U32;
      S      : constant Structures.Row_Access := Structures.Get (C, Ns);
      F      : constant Frames.Row_Access := Frames.Get (C, Nf);
      Ranged : Boolean;
      At_Row : U32;
   begin
      for I in 0 .. Last (Ns) loop
         if S (I).Kind = Code (Case_Kind) then
            Ranged := False;
            for K in 0 .. Last (S (I).Frames_Count) loop
               Ranged := Ranged or else F (Row_Index (S (I).Frames_First) + K).Ranges_Count /= 0;
            end loop;
            if Ranged then
               for K in 0 .. Last (S (I).Frames_Count) loop
                  At_Row := S (I).Frames_First + U32 (K);
                  if F (Row_Index (At_Row)).Ranges_Count = 0 and then At_Row /= S (I).Default_Frame then
                     Fail (C, T_Frame, At_Row, "frame" & K'Image & " of case structure" & I'Image
                           & " has no selector value and is not the default");
                  end if;
               end loop;
            end if;
         end if;
      end loop;
   end Case_Frames_Reachable;

   procedure Case_Range_Counts_Stated (C : in out Context) is
      Ns, Nf, No, Nr : U32;
      S              : constant Structures.Row_Access := Structures.Get (C, Ns);
      F              : constant Frames.Row_Access := Frames.Get (C, Nf);
      O              : constant Objects.Row_Access := Objects.Get (C, No);
      R              : constant Records.Row_Access := Records.Get (C, Nr);
      Ranges         : U32;
      K, Stop        : U32;
   begin
      Name_Attributes (C);
      for I in 0 .. Last (Ns) loop
         if S (I).Kind = Code (Case_Kind) then
            Ranges := 0;
            for J in 0 .. Last (S (I).Frames_Count) loop
               Ranges := Ranges + F (Row_Index (S (I).Frames_First) + J).Ranges_Count;
            end loop;
            if Ranges /= 0 then
               declare
                  Obj : constant Object_Row := O (Row_Index (S (I).Object));
               begin
                  if Obj.Record_Of < Nr then
                     K := Obj.Record_Of + 1;
                     Stop := R (Row_Index (Obj.Record_Of)).Scope_End;
                  else
                     K := 0;
                     Stop := 0;
                  end if;
               end;
               while K < Stop loop
                  if Is_Attribute (R (Row_Index (K)), Select_Count) then
                     if R (Row_Index (K)).Value /= Ranges then
                        Fail (C, T_Structure, U32 (I), "selectNRightType says" & R (Row_Index (K)).Value'Image
                              & ", its frames hold" & Ranges'Image & " ranges");
                     end if;
                     exit;
                  end if;
                  K := (if R (Row_Index (K)).Shape = Code (Object) then R (Row_Index (K)).Scope_End else K + 1);
               end loop;
            end if;
         end if;
      end loop;
   end Case_Range_Counts_Stated;

   procedure Structure_Kinds (C : in out Context) is
      Ns : U32;
      S  : constant Structures.Row_Access := Structures.Get (C, Ns);
   begin
      for I in 0 .. Last (Ns) loop
         Tally (C, U64 (S (I).Kind));
      end loop;
   end Structure_Kinds;

   Label_Len   : constant := 512;
   Max_Ranges  : constant := 64;
   Packed_Chars : constant := 4;
   Hex_Digits  : constant := 8;

   type Shape_Kind is (Boolean_Shape, Error_Shape, Number_Shape, Text_Shape);

   procedure Add (B : in out Unbounded_String; Text : String) is
      Room : constant Natural := Label_Len - Ada.Strings.Unbounded.Length (B);
   begin
      Append (B, Text (Text'First .. Text'First + Natural'Min (Text'Length, Room) - 1));
   end Add;

   function Is_Space (Ch : Character) return Boolean is (Ch in ' ' | ASCII.HT | ASCII.CR | ASCII.LF);

   procedure Trim_End (B : in out Unbounded_String) is
   begin
      while Ada.Strings.Unbounded.Length (B) > 0 and then Is_Space (Element (B, Ada.Strings.Unbounded.Length (B))) loop
         Delete (B, Ada.Strings.Unbounded.Length (B), Ada.Strings.Unbounded.Length (B));
      end loop;
   end Trim_End;

   function Unpack (V : U32) return String is
      Out_Text : Unbounded_String;
      Started  : Boolean := False;
      Ch       : U32;
   begin
      for I in reverse 0 .. Packed_Chars - 1 loop
         Ch := (V / 2 ** (8 * I)) mod 2 ** 8;
         if Ch /= 0 or else Started then
            Append (Out_Text, Character'Val (Ch));
            Started := True;
         end if;
      end loop;
      return To_String (Out_Text);
   end Unpack;

   function Canonical (Text : String) return String is
      B : Unbounded_String;
      I : Natural := Text'First;
   begin
      while I <= Text'Last loop
         if Text (I) = ',' then
            Trim_End (B);
            Add (B, ", ");
            I := I + 1;
            while I <= Text'Last and then Is_Space (Text (I)) loop
               I := I + 1;
            end loop;
         elsif Text (I) = '.' and then I + 1 <= Text'Last and then Text (I + 1) = '.' then
            Trim_End (B);
            Add (B, "..");
            I := I + 2;
            while I <= Text'Last and then Is_Space (Text (I)) loop
               I := I + 1;
            end loop;
         else
            Add (B, Text (I .. I));
            I := I + 1;
         end if;
      end loop;
      Trim_End (B);
      while Ada.Strings.Unbounded.Length (B) > 0 and then Is_Space (Element (B, 1)) loop
         Delete (B, 1, 1);
      end loop;
      return To_String (B);
   end Canonical;

   function Is_Hex (Ch : Character) return Boolean is (Ch in '0' .. '9' | 'a' .. 'f' | 'A' .. 'F');

   function Hex_Value (Ch : Character) return U32 is
     (case Ch is
        when '0' .. '9' => Character'Pos (Ch) - Character'Pos ('0'),
        when 'a' .. 'f' => Character'Pos (Ch) - Character'Pos ('a') + 10,
        when others     => Character'Pos (Ch) - Character'Pos ('A') + 10);

   function Replace_Pairs (Text : String; Pair : String; By : String) return String is
      B : Unbounded_String;
      I : Natural := Text'First;
   begin
      while I <= Text'Last loop
         if I + 1 <= Text'Last and then Text (I .. I + 1) = Pair then
            Add (B, By);
            I := I + 2;
         else
            Add (B, Text (I .. I));
            I := I + 1;
         end if;
      end loop;
      return To_String (B);
   end Replace_Pairs;

   function Unescape (Text : String) return String is
      A : Unbounded_String;
      I : Natural := Text'First;
   begin
      while I <= Text'Last loop
         if Text (I) = '\' and then I + 2 <= Text'Last and then Is_Hex (Text (I + 1)) and then Is_Hex (Text (I + 2))
         then
            Add (A, [Character'Val (Hex_Value (Text (I + 1)) * 16 + Hex_Value (Text (I + 2)))]);
            I := I + 3;
         else
            Add (A, Text (I .. I));
            I := I + 1;
         end if;
      end loop;
      return Replace_Pairs (Replace_Pairs (To_String (A), "\""", """"), "\\", "\");
   end Unescape;

   procedure Hex_Word (Text : String; Ok : out Boolean; V : out I32) is
      W : U32 := 0;
   begin
      Ok := Text'Length in 1 .. Hex_Digits and then (for all Ch of Text => Is_Hex (Ch));
      V := 0;
      if Ok then
         for Ch of Text loop
            W := W * 16 + Hex_Value (Ch);
         end loop;
         V := (if W < 2 ** 31 then I32 (W) else I32 (Long_Long_Integer (W) - 2 ** 32));
      end if;
   end Hex_Word;

   function From_Hex (Text : String; Out_Text : out Unbounded_String) return Boolean is
      From  : Natural := Text'First;
      Stop  : Natural;
      First : Boolean := True;
      Lo, Hi : I32;
      Ok1, Ok2 : Boolean;
   begin
      Out_Text := Null_Unbounded_String;
      loop
         Stop := Ada.Strings.Fixed.Index (Text (From .. Text'Last), ", ");
         declare
            W    : constant String := Text (From .. (if Stop = 0 then Text'Last else Stop - 1));
            Dots : constant Natural := Ada.Strings.Fixed.Index (W, "..");
         begin
            if not First then
               Add (Out_Text, ", ");
            end if;
            First := False;
            if Dots /= 0 then
               Hex_Word (W (W'First .. Dots - 1), Ok1, Lo);
               Hex_Word (W (Dots + 2 .. W'Last), Ok2, Hi);
               if not (Ok1 and then Ok2) then
                  return False;
               end if;
               Add (Out_Text, Img (Lo) & ".." & Img (Hi));
            else
               Hex_Word (W, Ok1, Lo);
               if not Ok1 then
                  return False;
               end if;
               Add (Out_Text, Img (Lo));
            end if;
         end;
         exit when Stop = 0;
         From := Stop + 2;
      end loop;
      return True;
   end From_Hex;

   function Numeric_Label (S : String) return Boolean is
      At_Ch : Natural := S'First;
   begin
      if At_Ch <= S'Last and then S (At_Ch) = '-' then
         At_Ch := At_Ch + 1;
      end if;
      if At_Ch > S'Last or else S (At_Ch) not in '0' .. '9' then
         return False;
      end if;
      return (for all Ch of S (At_Ch .. S'Last) => Ch in '0' .. '9' | '-' | ' ' | ',' | '.');
   end Numeric_Label;

   function Render_Number (R : Case_Range_Row; B : in out Unbounded_String) return Boolean is
   begin
      if R.Low_Bound = Code (Single) then
         Add (B, Img (R.Low));
      elsif R.Low_Bound = Code (Inclusive) and then R.High_Bound = Code (Inclusive) then
         if Long_Long_Integer (R.High) = Long_Long_Integer (R.Low) + 1 then
            Add (B, Img (R.Low) & ", " & Img (R.High));
         else
            Add (B, Img (R.Low) & ".." & Img (R.High));
         end if;
      elsif R.Low_Bound = Code (Inclusive) and then R.High_Bound = Code (Open) and then R.High = I32'Last then
         Add (B, Img (R.Low) & "..");
      elsif R.Low_Bound = Code (Open) and then R.High_Bound = Code (Inclusive) and then R.Low = I32'First then
         Add (B, ".." & Img (R.High));
      else
         return False;
      end if;
      return True;
   end Render_Number;

   type Range_List is array (1 .. Max_Ranges) of Case_Range_Row;

   procedure Selector_Labels_Match (C : in out Context) is
      Ns, Nf, Nr : U32;
      S          : constant Structures.Row_Access := Structures.Get (C, Ns);
      F          : constant Frames.Row_Access := Frames.Get (C, Nf);
      All_R      : constant Case_Ranges.Row_Access := Case_Ranges.Get (C, Nr);
   begin
      for I in 0 .. Last (Ns) loop
         if S (I).Kind = Code (Case_Kind) and then S (I).Shown /= None then
            declare
               Shown : constant Frame_Row := F (Row_Index (S (I).Shown));
               N     : constant Natural := Natural (Shown.Ranges_Count);
               Raw   : Unbounded_String;
               Want  : Unbounded_String;
               R     : Range_List;
               T     : Case_Range_Row;
               Texts : Boolean := False;
               Got   : Unbounded_String;
               Alt   : Unbounded_String;
               Blank : Boolean := True;
               Good  : Boolean := True;
            begin
               if N /= 0 and then N <= Max_Ranges
                 and then (S (I).Label.Len /= 0 or else S (I).Label_Short /= 0)
               then
                  if S (I).Label.Len /= 0 then
                     Add (Raw, Text (C, S (I).Label));
                  else
                     Add (Raw, Unpack (S (I).Label_Short));
                  end if;
                  Want := To_Unbounded_String (Canonical (To_String (Raw)));
                  if To_String (Want) = "Default" then
                     Want := Null_Unbounded_String;
                  elsif Ada.Strings.Unbounded.Length (Want) >= 9 and then Slice (Want, Ada.Strings.Unbounded.Length (Want) - 8, Ada.Strings.Unbounded.Length (Want)) = ", Default" then
                     Delete (Want, Ada.Strings.Unbounded.Length (Want) - 8, Ada.Strings.Unbounded.Length (Want));
                  end if;
                  for K in 1 .. N loop
                     R (K) := All_R (Row_Index (Shown.Ranges_First) + Row_Index (K - 1));
                  end loop;
                  for K in 2 .. N loop
                     for J in reverse 2 .. K loop
                        exit when R (J - 1).Order <= R (J).Order;
                        T := R (J - 1);
                        R (J - 1) := R (J);
                        R (J) := T;
                     end loop;
                  end loop;
                  declare
                     W        : constant String := To_String (Want);
                     Is_True  : constant Boolean := W = "True";
                     Is_False : constant Boolean := W = "False";
                     Is_Error : constant Boolean := W = "Error";
                     Is_Ok    : constant Boolean := W = "No Error";
                     Set      : constant Boolean := Is_True or else Is_Error;
                  begin
                     if Is_True or else Is_False or else Is_Error or else Is_Ok then
                        if N = 1
                          and then ((not Set and then R (1).Low_Bound = Code (Open)
                                     and then R (1).High_Bound = Code (Inclusive))
                                    or else (R (1).Low_Bound = Code (Single)
                                             and then R (1).Low = (if Set then 1 else 0)))
                        then
                           Tally (C, Shape_Kind'Pos (if Is_True or else Is_False then Boolean_Shape else Error_Shape));
                        else
                           Fail (C, T_Structure, U32 (I), "label """ & W & """ over" & N'Image & " ranges from "
                                 & Img (R (1).Low));
                        end if;
                     else
                        for K in 1 .. N loop
                           Texts := Texts or else R (K).Text_Form /= Code (Number_Form);
                        end loop;
                        for K in 1 .. N loop
                           if K > 1 then
                              Add (Got, ", ");
                           end if;
                           if Texts then
                              if R (K).Text_Form = Code (Number_Form) or else R (K).High_Text.Len /= 0 then
                                 Good := False;
                                 exit;
                              end if;
                              declare
                                 V : constant String :=
                                   (if R (K).Text_Form = Code (Packed_Text)
                                    then Unpack (U32 (Long_Long_Integer (R (K).Low) mod 2 ** 32))
                                    else Text (C, R (K).Text));
                              begin
                                 for Ch of V loop
                                    Blank := Blank and then Is_Space (Ch);
                                 end loop;
                                 Add (Got, """");
                                 Add (Got, V);
                                 Add (Got, """");
                              end;
                           elsif not Render_Number (R (K), Got) then
                              Good := False;
                              exit;
                           end if;
                        end loop;
                        if Good then
                           if Texts then
                              if To_String (Got) = W or else To_String (Got) = Unescape (W) then
                                 Tally (C, Shape_Kind'Pos (Text_Shape));
                              elsif not Blank then
                                 Fail (C, T_Structure, U32 (I), "label """ & W & """, shown frame's values "
                                       & To_String (Got));
                              end if;
                           elsif To_String (Got) = W or else (From_Hex (W, Alt) and then To_String (Got) = To_String (Alt))
                           then
                              Tally (C, Shape_Kind'Pos (Number_Shape));
                           elsif Numeric_Label (W) then
                              Fail (C, T_Structure, U32 (I), "label """ & W & """, shown frame's values "
                                    & To_String (Got));
                           end if;
                        end if;
                     end if;
                  end;
               end if;
            end;
         end if;
      end loop;
   end Selector_Labels_Match;

   function Kind_Is (K : Constant_Row; Kind : Constant_Kind) return Boolean is (K.Kind = Code (Kind));

   procedure Constant_Kinds (C : in out Context) is
      Nk : U32;
      K  : constant Constants.Row_Access := Constants.Get (C, Nk);
   begin
      for I in 0 .. Last (Nk) loop
         Tally (C, U64 (K (I).Kind));
      end loop;
   end Constant_Kinds;

   Path_Head_Len : constant := 8;
   Path_Code     : constant := 16#32#;

   procedure Typed_Path_Constants (C : in out Context) is
      Nk, Nt, Nv : U32;
      K          : constant Constants.Row_Access := Constants.Get (C, Nk);
      T          : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
      V          : constant Views.Row_Access := Views.Get (C, Nv);
      Is_Path    : Boolean;
   begin
      for I in 0 .. Last (Nk) loop
         if K (I).By_Type /= 0 and then K (I).Type_Of /= None and then K (I).Type_Of < Nv then
            Is_Path := T (Row_Index (V (Row_Index (K (I).Type_Of)).Resolved)).Code = Path_Code;
            if Kind_Is (K (I), Path_Kind) and then not Is_Path then
               Fail (C, T_Constant, U32 (I), "a path read by a type of another code");
            end if;
            if Is_Path then
               if not Kind_Is (K (I), Path_Kind) then
                  Fail (C, T_Constant, U32 (I), "a constant of a path type read as kind" & K (I).Kind'Image);
               else
                  declare
                     Raw : constant String := Text (C, K (I).Raw);
                  begin
                     if Raw'Length < Path_Head_Len or else Raw (Raw'First .. Raw'First + 3) /= "PTH0"
                       or else K (I).Text.First /= K (I).Raw.First + Path_Head_Len
                       or else K (I).Text.Len /= K (I).Raw.Len - Path_Head_Len
                     then
                        Fail (C, T_Constant, U32 (I), "its text is not the body of its flattened path");
                     end if;
                  end;
                  Tally (C, 0);
               end if;
            end if;
         end if;
      end loop;
   end Typed_Path_Constants;

   procedure Constant_Booleans_Binary (C : in out Context) is
      Nk : U32;
      K  : constant Constants.Row_Access := Constants.Get (C, Nk);
   begin
      for I in 0 .. Last (Nk) loop
         if Kind_Is (K (I), Boolean_Kind) and then K (I).Integer /= 0 and then K (I).Integer /= 1 then
            Fail (C, T_Constant, U32 (I), "a boolean of" & K (I).Integer'Image);
         end if;
      end loop;
   end Constant_Booleans_Binary;

   function Element_Size (C : Context; Array_Type : U32) return U64;

   procedure Constant_Elements_Owned (C : in out Context) is
      Nk, Nw, Nv, Nm : U32;
      K              : constant Constants.Row_Access := Constants.Get (C, Nk);
      W              : constant Derived_Words.Row_Access := Derived_Words.Get (C, Nw);
      V              : constant Views.Row_Access := Views.Get (C, Nv);
      M              : constant Members.Row_Access := Members.Get (C, Nm);
      Product        : U64;
      Element        : U32;
      Checked        : Boolean;
      Rowless        : Boolean;
   begin
      for I in 0 .. Last (Nk) loop
         declare
            X : constant Constant_Row := K (I);
         begin
            Checked := True;
            if Kind_Is (X, Array_Kind) then
               Product := (if X.Dims_Count /= 0 then 1 else 0);
               for J in 0 .. Last (X.Dims_Count) loop
                  Product := Product * U64 (W (Row_Index (X.Dims_First) + J).Value);
               end loop;
               if X.Integer < 0 or else U64 (X.Integer) /= Product then
                  Fail (C, T_Constant, U32 (I), "an element count of" & X.Integer'Image
                        & " for dimensions whose product is" & Product'Image);
               end if;
               Rowless := Product > Lw.Constant_Decode.Element_Rows_Max and then Element_Size (C, X.Type_Of) /= 0;
               if U64 (X.Elements_Count) /= (if Rowless then 0 else Product) then
                  Fail (C, T_Constant, U32 (I), X.Elements_Count'Image & " elements for dimensions whose product is"
                        & Product'Image);
               end if;
               Element := (if X.Type_Of < Nv then V (Row_Index (X.Type_Of)).Element else None);
               for J in 0 .. Last (X.Elements_Count) loop
                  if K (Row_Index (X.Elements_First) + J).Type_Of /= Element then
                     Fail (C, T_Constant, X.Elements_First + U32 (J), "an element not of its element type");
                  end if;
               end loop;
            elsif Kind_Is (X, Cluster_Kind) then
               if X.Dims_Count /= 0 then
                  Fail (C, T_Constant, U32 (I), "a cluster with" & X.Dims_Count'Image & " dimensions");
               end if;
               if X.Type_Of >= Nv then
                  Fail (C, T_Constant, U32 (I), "a cluster of no type");
                  Checked := False;
               elsif V (Row_Index (X.Type_Of)).Members_Count /= X.Elements_Count then
                  Fail (C, T_Constant, U32 (I), X.Elements_Count'Image & " members for a type of"
                        & V (Row_Index (X.Type_Of)).Members_Count'Image);
                  Checked := False;
               else
                  for J in 0 .. Last (X.Elements_Count) loop
                     if K (Row_Index (X.Elements_First) + J).Type_Of
                       /= M (Row_Index (V (Row_Index (X.Type_Of)).Members_First) + J).Type_Of
                     then
                        Fail (C, T_Constant, X.Elements_First + U32 (J), "a member not of its member's type");
                     end if;
                  end loop;
               end if;
            else
               if X.Elements_Count /= 0 or else X.Dims_Count /= 0 then
                  Fail (C, T_Constant, U32 (I), "kind" & X.Kind'Image & " with elements or dimensions");
               end if;
               Checked := False;
            end if;
            if Checked then
               for J in 0 .. Last (X.Elements_Count) loop
                  if K (Row_Index (X.Elements_First) + J).Object /= None then
                     Fail (C, T_Constant, X.Elements_First + U32 (J), "an element with an object");
                  end if;
                  if K (Row_Index (X.Elements_First) + J).By_Type /= 1 then
                     Fail (C, T_Constant, X.Elements_First + U32 (J), "an element not read by its type");
                  end if;
               end loop;
            end if;
         end;
      end loop;
   end Constant_Elements_Owned;

   Word_Len      : constant := 4;
   Timestamp_Len : constant := 16;
   Max_Value_Depth : constant := 64;

   function Number_Size (Code : U8) return U64 is
     (case Code is
        when 16#01# | 16#05# | 16#15# => 1,
        when 16#02# | 16#06# | 16#16# => 2,
        when 16#03# | 16#07# | 16#17# | 16#09# => 4,
        when 16#04# | 16#08# | 16#0a# => 8,
        when others => 0);

   Boolean_Code : constant := 16#21#;

   function Element_Size (C : Context; Array_Type : U32) return U64 is
      Nt, Nv  : U32;
      T       : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
      V       : constant Views.Row_Access := Views.Get (C, Nv);
      Element : U32;
      Code    : U8;
   begin
      if Array_Type >= Nv then
         return 0;
      end if;
      Element := V (Row_Index (Array_Type)).Element;
      if Element >= Nv then
         return 0;
      end if;
      Code := T (Row_Index (V (Row_Index (Element)).Resolved)).Code;
      return (if Code = Boolean_Code then 1 else Number_Size (Code));
   end Element_Size;

   procedure Value_Len
     (C : Context; X : Constant_Row; Depth : Natural; Known : out Boolean; N : out U64)
   is
      Nk, Nt, Nv : U32;
      K          : constant Constants.Row_Access := Constants.Get (C, Nk);
      T          : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
      V          : constant Views.Row_Access := Views.Get (C, Nv);
      At_Byte    : U64;
      Sub        : U64;
      Ok         : Boolean;
   begin
      Known := False;
      N := 0;
      if Depth > Max_Value_Depth then
         return;
      end if;
      if Kind_Is (X, Integer_Kind) or else Kind_Is (X, Float_Kind) then
         N := Number_Size (T (Row_Index (V (Row_Index (X.Type_Of)).Resolved)).Code);
         Known := N /= 0;
      elsif Kind_Is (X, Boolean_Kind) then
         N := 1;
         Known := True;
      elsif Kind_Is (X, Text_Kind) then
         Known := X.Text.First = X.Raw.First + Word_Len;
         N := Word_Len + U64 (X.Text.Len);
      elsif Kind_Is (X, Path_Kind) then
         Known := X.Text.First = X.Raw.First + Path_Head_Len;
         N := Path_Head_Len + U64 (X.Text.Len);
      elsif Kind_Is (X, Timestamp_Kind) then
         N := Timestamp_Len;
         Known := True;
      elsif Kind_Is (X, Refnum_Kind) then
         N := Word_Len;
         Known := True;
      elsif Kind_Is (X, Array_Kind) or else Kind_Is (X, Cluster_Kind) then
         if Kind_Is (X, Array_Kind) and then X.Elements_Count = 0 and then X.Integer /= 0 then
            Sub := Element_Size (C, X.Type_Of);
            N := Word_Len * U64 (X.Dims_Count) + U64 (X.Integer) * Sub;
            Known := Sub /= 0;
            return;
         end if;
         At_Byte := U64 (X.Raw.First) + Word_Len * U64 (X.Dims_Count);
         for J in 0 .. Last (X.Elements_Count) loop
            declare
               E : constant Constant_Row := K (Row_Index (X.Elements_First) + J);
            begin
               if U64 (E.Raw.First) /= At_Byte then
                  return;
               end if;
               Value_Len (C, E, Depth + 1, Ok, Sub);
               if not Ok or else Sub /= U64 (E.Raw.Len) then
                  return;
               end if;
               At_Byte := At_Byte + Sub;
            end;
         end loop;
         N := At_Byte - U64 (X.Raw.First);
         Known := True;
      end if;
   end Value_Len;

   procedure Array_Elements_In_Raw (C : in out Context) is
      Nk, Nt, Nv : U32;
      K          : constant Constants.Row_Access := Constants.Get (C, Nk);
      T          : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
      V          : constant Views.Row_Access := Views.Get (C, Nv);
      Size       : U64;
   begin
      for I in 0 .. Last (Nk) loop
         declare
            X : constant Constant_Row := K (I);
         begin
            if Kind_Is (X, Array_Kind) and then X.Elements_Count = 0 and then X.Integer /= 0 then
               Size := Element_Size (C, X.Type_Of);
               if Size = 0 then
                  Fail (C, T_Constant, U32 (I), X.Integer'Image & " elements of no fixed size and no rows");
               else
                  if U64 (X.Raw.Len) /= Word_Len * U64 (X.Dims_Count) + U64 (X.Integer) * Size then
                     Fail (C, T_Constant, U32 (I), X.Raw.Len'Image & " bytes hold" & X.Integer'Image & " elements of"
                           & Size'Image & " bytes");
                  end if;
                  Tally (C, U64 (T (Row_Index (V (Row_Index (V (Row_Index (X.Type_Of)).Element)).Resolved)).Code));
               end if;
            end if;
         end;
      end loop;
   end Array_Elements_In_Raw;

   procedure Constant_Raw_Is_Value (C : in out Context) is
      Nk    : U32;
      K     : constant Constants.Row_Access := Constants.Get (C, Nk);
      N     : U64;
      Known : Boolean;
   begin
      for I in 0 .. Last (Nk) loop
         if K (I).By_Type /= 0 and then K (I).Raw.Len /= 0 and then not Kind_Is (K (I), Undecoded)
           and then K (I).Object /= None
         then
            Value_Len (C, K (I), 0, Known, N);
            if not Known then
               Fail (C, T_Constant, U32 (I), "its parts do not lie end to end in its" & K (I).Raw.Len'Image & " bytes");
            elsif N /= U64 (K (I).Raw.Len) then
               declare
                  Raw : constant String := Text (C, K (I).Raw);
               begin
                  if N + 1 = U64 (Raw'Length) and then (for all Ch of Raw => Ch = Character'Val (0)) then
                     Tally (C, U64 (K (I).Kind));
                  else
                     Fail (C, T_Constant, U32 (I), Raw'Length'Image & " bytes hold a value of" & N'Image);
                  end if;
               end;
            end if;
         end if;
      end loop;
   end Constant_Raw_Is_Value;

   Seconds_1970 : constant := 2082844800;
   Seconds_2100 : constant := 6255590400;

   procedure Constant_Timestamps_Dated (C : in out Context) is
      Nk : U32;
      K  : constant Constants.Row_Access := Constants.Get (C, Nk);
   begin
      for I in 0 .. Last (Nk) loop
         if Kind_Is (K (I), Timestamp_Kind) then
            if K (I).Integer = 0 and then K (I).Fraction = 0 then
               Tally (C, 0);
            else
               Tally (C, 1);
               if K (I).Integer < Seconds_1970 or else K (I).Integer >= Seconds_2100 then
                  Fail (C, T_Constant, U32 (I), K (I).Integer'Image & " s after 1904");
               end if;
            end if;
         end if;
      end loop;
   end Constant_Timestamps_Dated;

   Path_Body_Head : constant := 4;
   Path_Other     : constant := 4;

   procedure Constant_Path_Parts (C : in out Context) is
      Nk, Nt : U32;
      K      : constant Constants.Row_Access := Constants.Get (C, Nk);
      T      : constant Derived_Texts.Row_Access := Derived_Texts.Get (C, Nt);
      Count  : U32;
      Base   : U32;
      Want   : U32;
      Next   : U64;
   begin
      for I in 0 .. Last (Nk) loop
         declare
            X : constant Constant_Row := K (I);
         begin
            if not Kind_Is (X, Path_Kind) then
               if X.Parts_Count /= 0 then
                  Fail (C, T_Constant, U32 (I), "kind" & X.Kind'Image & " with" & X.Parts_Count'Image & " parts");
               end if;
            else
               declare
                  Body_Text : constant String := Text (C, X.Text);
                  F         : constant Natural := Body_Text'First;
               begin
                  if Body_Text'Length < Path_Body_Head then
                     Fail (C, T_Constant, U32 (I), "a path body of" & Body_Text'Length'Image & " bytes");
                  else
                     Count := U32 (Character'Pos (Body_Text (F + 2))) * 256 + U32 (Character'Pos (Body_Text (F + 3)));
                     Base := U32 (Character'Pos (Body_Text (F))) * 256 + U32 (Character'Pos (Body_Text (F + 1)));
                     Want := (if Base < Path_Other then Base else Path_Other);
                     if X.Path_Base /= Want then
                        Fail (C, T_Constant, U32 (I), "base" & X.Path_Base'Image & ", its body says" & Base'Image);
                     end if;
                     if X.Parts_Count /= Count then
                        Fail (C, T_Constant, U32 (I), X.Parts_Count'Image & " parts, its body says" & Count'Image);
                     end if;
                     Next := U64 (X.Text.First) + Path_Body_Head;
                     for J in 0 .. Last (X.Parts_Count) loop
                        declare
                           P : constant Text_Row := T (Row_Index (X.Parts_First) + J);
                        begin
                           if U64 (P.Content.First) /= Next + 1 then
                              Fail (C, T_Constant, U32 (I), "part" & J'Image & " at" & P.Content.First'Image);
                           end if;
                           Next := U64 (P.Content.First) + U64 (P.Content.Len);
                        end;
                     end loop;
                     if Next /= U64 (X.Text.First) + U64 (X.Text.Len) then
                        Fail (C, T_Constant, U32 (I), "its parts end at" & Next'Image);
                     end if;
                     Tally (C, U64 (X.Path_Base));
                  end if;
               end;
            end if;
         end;
      end loop;
   end Constant_Path_Parts;

   function Structure_Laws return Law_List is
     [(Name => S ("structure_frames_owned"),
       Statement => S ("the frames are the structures' runs, each naming its structure and place, then the top frames; a structure shows and defaults to frames of its own"),
       Needs => Tables ([T_Structure, T_Frame]), Check => Structure_Frames_Owned'Access, others => <>),
      (Name => S ("top_frames_are_diagrams"),
       Statement => S ("every diagram root has one top frame, a frame object whose parent is that root"),
       Needs => Tables ([T_Frame, T_Object]), Check => Top_Frames_Are_Diagrams'Access, others => <>),
      (Name => S ("case_frames_reachable"),
       Statement => S ("every frame of a case structure with selector values has values or is the default"),
       Needs => Tables ([T_Structure, T_Frame]), Check => Case_Frames_Reachable'Access, others => <>),
      (Name => S ("case_range_counts_stated"),
       Statement => S ("the selectNRightType of a case structure counts the selector ranges of its frames"),
       Needs => Tables ([T_Structure, T_Frame, T_Object, T_Record, T_Attribute]),
       Check => Case_Range_Counts_Stated'Access, others => <>),
      (Name => S ("structure_kinds"),
       Statement => S ("the number of structures of each kind equals the pinned table"),
       Needs => Tables ([T_Structure]), Check => Structure_Kinds'Access, Key => Enum_Key,
       Key_Enum => S ("lw_structure_kind"),
       Pins => S ("structure_for=5986;structure_while=2032;structure_case=16725;structure_stacked_sequence=498" &
                  ";structure_flat_sequence=808;structure_disable=1467;structure_event=532" &
                  ";structure_timed_loop=6;structure_in_place=960;structure_math_script=1"), others => <>),
      (Name => S ("selector_labels_match"),
       Statement => S ("the selector values of a case structure's shown frame read as its selector label; the agreements by kind, boolean 0, error 1, number 2, text 3, equal the pinned table"),
       Needs => Tables ([T_Structure, T_Frame, T_Case_Range]), Check => Selector_Labels_Match'Access,
       Pins => S ("0=7887;1=3777;2=1394;3=1214"), others => <>)];

   function Constant_Laws return Law_List is
     [(Name => S ("constant_kinds"), Statement => S ("the number of constants of each kind equals the pinned table"),
       Needs => Tables ([T_Constant]), Check => Constant_Kinds'Access, Key => Enum_Key,
       Key_Enum => S ("lw_constant_kind"),
       Pins => S ("constant_undecoded=2612;constant_integer=72169;constant_float=317837;constant_boolean=21730" &
                  ";constant_text=31965;constant_path=1432;constant_array=7324;constant_cluster=8567" &
                  ";constant_refnum=1990;constant_timestamp=138"), others => <>),
      (Name => S ("typed_path_constants"),
       Statement => S ("a constant whose type resolves to a path is read by that type as a path whose text is the body of the flattened path it holds, and no other typed constant is a path; the typed path constants equal the pinned count"),
       Needs => Tables ([T_Constant]), Check => Typed_Path_Constants'Access, Key => Hex_Key, Pins => S ("0x0=1432"),
       others => <>),
      (Name => S ("constant_booleans_binary"), Statement => S ("every boolean constant is 0 or 1"),
       Needs => Tables ([T_Constant]), Check => Constant_Booleans_Binary'Access, others => <>),
      (Name => S ("constant_elements_owned"),
       Statement => S ("only an array or a cluster constant has elements: an array as many as the product of its dimensions, its element count, but none when that exceeds LW_CONSTANT_ELEMENT_ROWS_MAX and its element type is a number or a boolean, each of its element type; a cluster no dimensions and one per member of its type's view, each of that member's type; they stand for no object and are read by their types"),
       Needs => Tables ([T_Constant, T_Derived_Word]), Check => Constant_Elements_Owned'Access, others => <>),
      (Name => S ("array_elements_in_raw"),
       Statement => S ("an array constant given no rows for its elements holds them in its raw bytes after its dimensions, its element count times its element size; how many there are, by element type code, equals the pinned table"),
       Needs => Tables ([T_Constant]), Check => Array_Elements_In_Raw'Access, Key => Hex_Key, Pins => S ("0x5=38;0xa=18"),
       others => <>),
      (Name => S ("constant_raw_is_value"),
       Statement => S ("the raw bytes of a constant read by its type are its flattened value, its parts end to end, or, when every byte is zero, that value and one byte more; the constants held with that byte more, by kind, equal the pinned table"),
       Needs => Tables ([T_Constant]), Check => Constant_Raw_Is_Value'Access, Key => Enum_Key,
       Key_Enum => S ("lw_constant_kind"),
       Pins => S ("constant_integer=3323;constant_float=366;constant_text=1977;constant_array=2169" &
                  ";constant_cluster=2157;constant_refnum=1249;constant_timestamp=49"), others => <>),
      (Name => S ("constant_timestamps_dated"),
       Statement => S ("a timestamp constant is the zero of 1904-01-01 00:00 UTC or a moment from 1970 to 2100; the zero (0) and dated (1) timestamps equal the pinned counts"),
       Needs => Tables ([T_Constant]), Check => Constant_Timestamps_Dated'Access, Expect_Documents => 1,
       Expect_Violations => 1,
       Reason => S ("one timestamp of -32400 s, nine hours before the zero, in a snippet of NI XNET frame timing"),
       Pins => S ("0=122;1=16"), others => <>),
      (Name => S ("constant_path_parts"),
       Statement => S ("a path constant's parts are the components its body counts, end to end after its head, and its base is the type its body names; no other constant has parts; the path constants by base equal the pinned table"),
       Needs => Tables ([T_Constant, T_Derived_Text]), Check => Constant_Path_Parts'Access, Key => Enum_Key,
       Key_Enum => S ("lw_path_base"), Pins => S ("path_absolute=1172;path_relative=238;path_not_a_path=22"),
       others => <>)];

end Graph_Laws;
