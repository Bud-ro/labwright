with Lw.Object_Work;
with Lw.Graph_Ids;   use Lw.Graph_Ids;
with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Selectors;   use Lw.Selectors;

package body Lw.Structures is

   Disabled_Label : constant String := "disabled";

   procedure Kind_Of (Class : U16; Known : out Boolean; Kind : out Structure_Kind) is
   begin
      Known := True;
      Kind := Other;
      if Of_Class (Class, For_Loop) then
         Kind := For_Loop;
      elsif Of_Class (Class, While_Loop) then
         Kind := While_Loop;
      elsif Of_Class (Class, Case_Structure) then
         Kind := Case_Kind;
      elsif Of_Class (Class, Graph_Ids.Stacked_Sequence) then
         Kind := Stacked_Sequence;
      elsif Of_Class (Class, Graph_Ids.Flat_Sequence) then
         Kind := Flat_Sequence;
      elsif Of_Class (Class, Disable_Structure) then
         Kind := Disable;
      elsif Of_Class (Class, Event_Structure) then
         Kind := Event;
      elsif Of_Class (Class, Graph_Ids.Timed_Loop) then
         Kind := Timed_Loop;
      elsif Of_Class (Class, Graph_Ids.In_Place) then
         Kind := In_Place;
      elsif Of_Class (Class, Graph_Ids.Math_Script) then
         Kind := Math_Script;
      else
         Known := False;
      end if;
   end Kind_Of;

   function Is_Framed (C : U16) return Boolean is
     (Of_Class (C, Case_Structure) or else Of_Class (C, Disable_Structure) or else Of_Class (C, Event_Structure)
      or else Of_Class (C, Graph_Ids.Stacked_Sequence));

   function Bound_Of (Raw : U32) return Bound is
     (if Raw = Bound_Value (Inclusive) then Inclusive elsif Raw = Bound_Value (Open) then Open else Single);

   procedure Push_Frame (Frame_List : in out U32_Array; Count : in out Length; R : Index; Failed : in out Boolean) with
     Pre  => Frame_List'First = 0 and then Count <= Frame_List'Length,
     Post => Count <= Frame_List'Length
   is
   begin
      if Count = Frame_List'Length then
         Failed := True;
         return;
      end if;
      Frame_List (Count) := U32 (R);
      Count := Count + 1;
   end Push_Frame;

   procedure Frames_Within
     (Objects : Object_Row_Array; R : Big; Frame_List : in out U32_Array; Count : in out Length;
      Failed  : in out Boolean)
   with
     Pre  => Has_Row (Objects, R) and then Frame_List'First = 0 and then Count <= Frame_List'Length,
     Post => Count <= Frame_List'Length
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length and then Count <= Frame_List'Length);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Graph_Ids.Frame) then
            Push_Frame (Frame_List, Count, C, Failed);
         end if;
         C := Child_End (Objects, C);
      end loop;
   end Frames_Within;

   procedure Collect_Frames
     (Objects : Object_Row_Array; R : Big; Frame_List : in out U32_Array; Count : out Length; Failed : in out Boolean)
   with
     Pre  => Has_Row (Objects, R) and then Frame_List'First = 0,
     Post => Count <= Frame_List'Length
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
   begin
      Count := 0;
      Frames_Within (Objects, R, Frame_List, Count, Failed);
      if not Of_Class (Class_Of (Objects, R), Graph_Ids.Flat_Sequence) then
         return;
      end if;
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length and then Count <= Frame_List'Length);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Graph_Ids.Sequence_Frame) then
            Frames_Within (Objects, C, Frame_List, Count, Failed);
         end if;
         C := Child_End (Objects, C);
      end loop;
   end Collect_Frames;

   procedure Selector_Label
     (Pool : Byte_Array; Objects : Object_Row_Array; R : Big; Label : out Span; Short : out U32)
   with
     Pre => Has_Row (Objects, R) and then Pool'First = 0
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
   begin
      Label := Empty;
      Short := 0;
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Graph_Ids.Case_Selector_Label) then
            if Objects (C).Label.Len /= 0 then
               Label := Trimmed_Label (Pool, Objects, C);
            else
               Short := Objects (C).Short_Text;
            end if;
            return;
         end if;
         C := Child_End (Objects, C);
      end loop;
   end Selector_Label;

   function Lower (B : U8) return U8 is
     (if B in Character'Pos ('A') .. Character'Pos ('Z') then B + (Character'Pos ('a') - Character'Pos ('A')) else B);

   function Says_Disabled (Pool : Byte_Array; S : Span) return Boolean is
     (Pool'First = 0 and then Big (S.Len) = Disabled_Label'Length
      and then (for all K in 0 .. Big (S.Len) - 1 =>
                  Lower (Pool (Big (S.First) + K)) = Character'Pos (Disabled_Label (Positive (K + 1)))))
   with Pre => Pool'First = 0 and then Label_In (Pool, S);

   function Shows_Disabled (Pool : Byte_Array; Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R) and then Pool'First = 0
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
   begin
      if not Of_Class (Class_Of (Objects, R), Disable_Structure) then
         return False;
      end if;
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Graph_Ids.Case_Selector_Label) then
            return Says_Disabled (Pool, Trimmed_Label (Pool, Objects, C));
         end if;
         C := Child_End (Objects, C);
      end loop;
      return False;
   end Shows_Disabled;

   function Range_Row (S : Selector; Order : Length; Strings : Pool_String_Array; Count : Length) return Case_Range_Row
   with
     Pre => Strings'First = 0 and then Count <= Strings'Length
   is
      Row : Case_Range_Row;
      Str : Pool_String;
   begin
      Row := (Low => S.Low, High => S.High, Low_Bound => Code (Bound_Of (S.Low_Bound)),
              High_Bound => Code (Bound_Of (S.High_Bound)),
              Text_Form => Code (Number_Form), Text => Empty, High_Text => Empty, Order => U32 (Order));
      if Count = 0 then
         return Row;
      end if;
      Row.Text_Form := Code (Text);
      if S.Low < 0 or else Big (S.Low) >= Count then
         return Row;
      end if;
      Str := Strings (Big (S.Low));
      if not Str.Is_Span then
         Row.Text_Form := Code (Packed_Text);
         Row.Low := Lw.Object_Work.Signed (Str.Packed);
         return Row;
      end if;
      Row.Text := Str.Text;
      if S.High /= S.Low and then S.High >= 0 and then Big (S.High) < Count and then Strings (Big (S.High)).Is_Span then
         Row.High_Text := Strings (Big (S.High)).Text;
      end if;
      return Row;
   end Range_Row;

   procedure Frame_Ranges
     (K       : Length;
      Sel     : Selector_Array;
      Sel_N   : Length;
      Strings : Pool_String_Array;
      Str_N   : Length;
      Ranges  : in out Case_Range_Row_Array;
      N       : in out Structure_Counts)
   with
     Pre  => Sel'First = 0 and then Sel_N <= Sel'Length and then Strings'First = 0 and then Str_N <= Strings'Length
       and then Ranges'First = 0 and then N.Ranges <= Ranges'Length,
     Post => N.Ranges <= Ranges'Length and then N.Ranges >= N.Ranges'Old and then N.Frames = N.Frames'Old
       and then N.Structures = N.Structures'Old
   is
   begin
      for Order in 0 .. Sel_N - 1 loop
         pragma Loop_Invariant (N.Ranges <= Ranges'Length and then N.Ranges >= N.Ranges'Loop_Entry
                                and then N.Frames = N.Frames'Loop_Entry
                                and then N.Structures = N.Structures'Loop_Entry);
         if Big (Sel (Order).Frame) = K then
            if N.Ranges = Ranges'Length then
               N.Failed := True;
               return;
            end if;
            Ranges (N.Ranges) := Range_Row (Sel (Order), Order, Strings, Str_N);
            N.Ranges := N.Ranges + 1;
         end if;
      end loop;
   end Frame_Ranges;

   procedure Add_Frames
     (Frame_List : U32_Array;
      Count      : Length;
      Srow       : U32;
      Sel        : Selector_Array;
      Sel_N      : Length;
      Strings    : Pool_String_Array;
      Str_N      : Length;
      Frame_Of   : in out U32_Array;
      Frames     : in out Frame_Row_Array;
      Ranges     : in out Case_Range_Row_Array;
      N          : in out Structure_Counts)
   with
     Pre  => Frame_List'First = 0 and then Count <= Frame_List'Length and then Sel'First = 0
       and then Sel_N <= Sel'Length and then Strings'First = 0 and then Str_N <= Strings'Length
       and then Frame_Of'First = 0 and then Frames'First = 0 and then N.Frames <= Frames'Length
         and then Ranges'First = 0
       and then N.Ranges <= Ranges'Length,
     Post => N.Frames <= Frames'Length and then N.Ranges <= Ranges'Length and then N.Structures = N.Structures'Old
   is
      Ranges_First : Length;
      Fr           : U32;
   begin
      for K in 0 .. Count - 1 loop
         pragma Loop_Invariant (N.Frames <= Frames'Length and then N.Ranges <= Ranges'Length
                                and then N.Structures = N.Structures'Loop_Entry);
         Ranges_First := N.Ranges;
         Frame_Ranges (K, Sel, Sel_N, Strings, Str_N, Ranges, N);
         if N.Frames = Frames'Length then
            N.Failed := True;
            return;
         end if;
         Fr := Frame_List (K);
         if Big (Fr) < Frame_Of'Length then
            Frame_Of (Big (Fr)) := U32 (N.Frames);
         end if;
         Frames (N.Frames) := (Object => Fr, Structure => Srow, Index => U32 (K), Ranges_First => U32 (Ranges_First),
                               Ranges_Count => U32 (N.Ranges - Ranges_First), Flags => 0);
         N.Frames := N.Frames + 1;
      end loop;
   end Add_Frames;

   procedure One_Structure
     (Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      R          : Big;
      Kind       : Structure_Kind;
      Frame_List : in out U32_Array;
      Sel        : in out Selector_Array;
      Strings    : in out Pool_String_Array;
      Frame_Of   : in out U32_Array;
      Structures : in out Structure_Row_Array;
      Frames     : in out Frame_Row_Array;
      Ranges     : in out Case_Range_Row_Array;
      N          : in out Structure_Counts)
   with
     Pre  => Records'First = 0 and then Pool'First = 0 and then Has_Row (Objects, R) and then Facts'First = 0
       and then Facts'Length = Objects'Length
       and then Frame_Of'First = 0 and then Frame_Of'Length = Objects'Length and then Frame_List'First = 0
         and then Sel'First = 0
       and then Strings'First = 0 and then Fits (N, Structures, Frames, Ranges),
     Post => Fits (N, Structures, Frames, Ranges)
   is
      F           : constant Facts_Row := Facts (R);
      Count       : Length;
      Sel_N       : Length := 0;
      Str_N       : Length := 0;
      First       : constant Length := N.Frames;
      Shown       : U32 := None;
      Default     : U32 := None;
      Label       : Span;
      Short       : U32;
      Idx         : U32;
      D           : U32;
   begin
      if N.Structures = Structures'Length then
         N.Failed := True;
         return;
      end if;
      Collect_Frames (Objects, R, Frame_List, Count, N.Failed);
      if F.Selector_Ranges /= None and then Big (F.Selector_Ranges) < Records'Length then
         Read_Selectors (Records, Big (F.Selector_Ranges), Sel, Sel_N, N.Failed);
      end if;
      if F.Selector_Strings /= None and then Big (F.Selector_Strings) < Records'Length then
         Read_Strings (Records, Big (F.Selector_Strings), Strings, Str_N, N.Failed);
      end if;
      Add_Frames (Frame_List, Count, U32 (N.Structures), Sel, Sel_N, Strings, Str_N, Frame_Of, Frames, Ranges, N);
      if N.Frames - First /= Count then
         N.Failed := True;
         return;
      end if;
      if Is_Framed (Class_Of (Objects, R)) then
         Idx := (if F.D_Idx.Known then F.D_Idx.Value else 0) and Shown_Mask;
         if Big (Idx) < Count then
            Shown := U32 (First + Big (Idx));
         end if;
      elsif Count = 1 then
         Shown := U32 (First);
      end if;
      if Shown /= None and then Kind = Disable and then Big (Shown) < N.Frames
        and then Shows_Disabled (Pool, Objects, R)
      then
         Frames (Big (Shown)).Flags := Frame_Disabled;
      end if;
      if Kind = Case_Kind then
         D := (if F.Select_Default.Known then F.Select_Default.Value else First_Frame_Default);
         if D /= No_Default_Frame and then Big (D) < Count then
            Default := U32 (First + Big (D));
         end if;
      end if;
      Selector_Label (Pool, Objects, R, Label, Short);
      Structures (N.Structures) :=
        (Object => U32 (R), Kind => Code (Kind), Frames_First => U32 (First), Frames_Count => U32 (Count), Shown => Shown,
         Default_Frame => Default, Label => Label, Label_Short => Short);
      N.Structures := N.Structures + 1;
   end One_Structure;

   procedure Top_Frame
     (Objects  : Object_Row_Array;
      R        : Big;
      Frame_Of : in out U32_Array;
      Frames   : in out Frame_Row_Array;
      N        : in out Structure_Counts)
   with
     Pre  => Has_Row (Objects, R) and then Frame_Of'First = 0 and then Frame_Of'Length = Objects'Length
       and then Frames'First = 0
       and then N.Frames <= Frames'Length,
     Post => N.Frames <= Frames'Length and then N.Ranges = N.Ranges'Old and then N.Structures = N.Structures'Old
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length and then N.Frames <= Frames'Length
                                and then N.Ranges = N.Ranges'Loop_Entry
                                and then N.Structures = N.Structures'Loop_Entry);
         pragma Loop_Variant (Increases => C);
         if Role_Of (Objects, C) = Code (Frame_Role) and then Frame_Of (C) = None then
            if N.Frames = Frames'Length then
               N.Failed := True;
               return;
            end if;
            Frame_Of (C) := U32 (N.Frames);
            Frames (N.Frames) := (Object => U32 (C), Structure => None, Index => 0, Ranges_First => U32 (N.Ranges),
                                  Ranges_Count => 0, Flags => 0);
            N.Frames := N.Frames + 1;
            return;
         end if;
         C := Child_End (Objects, C);
      end loop;
   end Top_Frame;

   procedure Root_Frames
     (Objects  : Object_Row_Array;
      Frame_Of : in out U32_Array;
      Frames   : in out Frame_Row_Array;
      N        : in out Structure_Counts)
   with
     Pre  => Objects'First = 0 and then Frame_Of'First = 0 and then Frame_Of'Length = Objects'Length
       and then Frames'First = 0
       and then N.Frames <= Frames'Length,
     Post => N.Frames <= Frames'Length and then N.Ranges = N.Ranges'Old and then N.Structures = N.Structures'Old
   is
   begin
      for R in Objects'Range loop
         pragma Loop_Invariant (N.Frames <= Frames'Length and then N.Ranges = N.Ranges'Loop_Entry
                                and then N.Structures = N.Structures'Loop_Entry);
         if In_Diagram (Objects, R) and then Objects (R).Parent = None then
            Top_Frame (Objects, R, Frame_Of, Frames, N);
         end if;
      end loop;
   end Root_Frames;

   procedure Build
     (Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Frame_List : in out U32_Array;
      Sel        : in out Selector_Array;
      Strings    : in out Pool_String_Array;
      Frame_Of   : out U32_Array;
      Structures : in out Structure_Row_Array;
      Frames     : in out Frame_Row_Array;
      Ranges     : in out Case_Range_Row_Array;
      N          : out Structure_Counts)
   is
      Known : Boolean;
      Kind  : Structure_Kind;
   begin
      N := (Structures => 0, Frames => 0, Ranges => 0, Failed => False);
      Frame_Of := [others => None];
      for R in Objects'Range loop
         pragma Loop_Invariant (Fits (N, Structures, Frames, Ranges));
         if In_Diagram (Objects, R) then
            Kind_Of (Objects (R).Class_Code, Known, Kind);
            if Known then
               One_Structure (Records, Pool, Objects, Facts, R, Kind, Frame_List, Sel, Strings, Frame_Of,
                              Structures, Frames, Ranges, N);
            end if;
         end if;
      end loop;
      Root_Frames (Objects, Frame_Of, Frames, N);
   end Build;

end Lw.Structures;
